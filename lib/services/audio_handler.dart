import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'crash_log.dart';

class MusicHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  // Singleton lié à la vie du service : ses abonnements vivent aussi longtemps.
  final AudioPlayer _player = AudioPlayer(
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 45),
        maxBufferDuration: Duration(minutes: 3),
        bufferForPlaybackDuration: Duration(seconds: 2),
        bufferForPlaybackAfterRebufferDuration: Duration(seconds: 5),
        prioritizeTimeOverSizeThresholds: true,
      ),
    ),
  );
  ConcatenatingAudioSource? _source;

  /// 20 derniers titres joués, le plus récent en premier.
  final ValueNotifier<List<MediaItem>> history =
  ValueNotifier<List<MediaItem>>(const []);
  MediaItem? _lastItem;
  static const _historyMax = 20;

  bool _shuffleOn = false;

  // Lecture aléatoire globale : file infinie alimentée par lots
  bool _endless = false;
  bool _refilling = false;
  Future<List<MediaItem>> Function()? _fetchMore;
  static const _refillThreshold = 5;
  static const _trimAfter = 30;
  static const _keepBehind = 10;

  // --- Reprise automatique après une erreur (réseau coupé, Wi-Fi qui change...) ---
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);
  Timer? _retryTimer;
  int _retries = 0;
  bool _wantsPlay = false;
  static const _maxRetries = 5;

  // ---------- Audit des écoutes : Seuil d'une minute ----------
  static const _listenThreshold = Duration(seconds: 60);

  /// Durée de lecture requise pour compter une écoute : 1 minute, ou presque
  /// toute la durée pour un morceau plus court (sinon il ne serait jamais compté).
  Duration _thresholdFor(MediaItem? item) {
    final d = item?.duration;
    if (d == null || d == Duration.zero) return _listenThreshold;
    final nearlyAll = d - const Duration(seconds: 3);
    if (nearlyAll >= _listenThreshold) return _listenThreshold;
    return nearlyAll < const Duration(seconds: 10)
        ? const Duration(seconds: 10)
        : nearlyAll;
  }

  /// Appelé une seule fois par titre, après la durée effective requise.
  void Function(MediaItem item)? onListened;

  Timer? _listenTimer;
  Duration _listenLeft = _listenThreshold;
  DateTime? _listenSince; // début du segment de lecture en cours
  bool _listenCounted = false;

  void _resetListen() {
    _listenTimer?.cancel();
    _listenTimer = null;
    _listenSince = null;
    _listenLeft = _thresholdFor(_lastItem);
    _listenCounted = false;
  }

  /// Démarre ou met en pause le minuteur selon l'état réel du lecteur :
  /// en lecture ET données prêtes (la mise en mémoire tampon ne compte pas).
  void _updateListenTimer() {
    final s = _player.playerState;
    final active = s.playing && s.processingState == ProcessingState.ready;
    final item = _lastItem;

    if (active && !_listenCounted && item != null) {
      if (_listenTimer != null) return; // déjà en cours
      _listenSince = DateTime.now();
      _listenTimer = Timer(_listenLeft, () {
        _listenTimer = null;
        _listenSince = null;
        _listenLeft = Duration.zero;
        _listenCounted = true;
        final current = _lastItem;
        if (current != null) onListened?.call(current);
      });
    } else if (_listenTimer != null) {
      // Pause ou tampon : on retire le temps déjà écoulé et on arrête le minuteur
      final since = _listenSince;
      if (since != null) {
        final left = _listenLeft - DateTime.now().difference(since);
        _listenLeft = left < Duration.zero ? Duration.zero : left;
      }
      _listenTimer!.cancel();
      _listenTimer = null;
      _listenSince = null;
    }
  }

  String _hhmm() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  void _onPlayerError(Object e) {
    CrashLog.write('Lecture', e);
    lastError.value = '${_hhmm()} · $e';
    if (_source == null || _retries >= _maxRetries) {
      playbackState.add(playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        playing: false,
      ));
      return;
    }
    _retryTimer?.cancel();
    final delay = Duration(seconds: 2 << _retries); // 2, 4, 8, 16, 32 s
    _retries++;
    _retryTimer = Timer(delay, () => unawaited(_recover()));
  }

  /// Recharge la file à la même position et reprend si on lisait.
  Future<void> _recover() => _serial<void>(() async {
    final src = _source;
    if (src == null) return;
    final index = _player.currentIndex ?? 0;
    final position = _player.position;
    final resume = _wantsPlay;
    try {
      await _player.setAudioSource(src,
          initialIndex: index, initialPosition: position);
      if (resume) unawaited(_player.play());
    } catch (e) {
      _onPlayerError(e);
    }
  });

  // Toutes les modifications de la file passent par ce verrou : pas de
  // course entre ajout, suppression, déplacement et rechargement.
  Future<void> _lock = Future.value();
  Future<T> _serial<T>(Future<T> Function() action) {
    final c = Completer<T>();
    _lock = _lock.then((_) async {
      try {
        c.complete(await action().timeout(const Duration(seconds: 30)));
      } catch (e, st) {
        CrashLog.write('File de lecture', e, st);
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  MusicHandler() {
    _init();
  }

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    _player.playbackEventStream.listen(
          (event) => playbackState.add(_transform(event)),
      onError: (Object e, StackTrace st) => _onPlayerError(e),
    );

    _player.playingStream.listen((p) => _wantsPlay = p);

    _player.playerStateStream.listen((_) => _updateListenTimer());

    // Titre courant (lu dans le tag de la source) + alimentation de l'historique
    _player.sequenceStateStream
        .map((s) => s?.currentSource?.tag as MediaItem?)
        .distinct()
        .listen((item) {
      if (item == null) return;
      final prev = _lastItem;
      if (prev != null && prev.id != item.id) _pushHistory(prev);
      _lastItem = item;
      mediaItem.add(item);
      _resetListen(); // nouveau titre : le compteur repart de zéro
      _updateListenTimer();
    });

    _player.currentIndexStream.listen((i) {
      if (i != null) _maybeRefill(i);
    });

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.ready) {
        _retries = 0; // la lecture a repris : on remet le compteur à zéro
        _retryTimer?.cancel();
      }
      if (state == ProcessingState.completed && _source != null) {
        _player.pause();
        _player.seek(Duration.zero, index: 0);
      }
    });
  }

  void _pushHistory(MediaItem item) {
    final list = [item, ...history.value.where((m) => m.id != item.id)];
    history.value = list.length > _historyMax ? list.sublist(0, _historyMax) : list;
  }

  PlaybackState _transform(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex,
      shuffleMode: (_shuffleOn || _endless)
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: const {
        LoopMode.off: AudioServiceRepeatMode.none,
        LoopMode.one: AudioServiceRepeatMode.one,
        LoopMode.all: AudioServiceRepeatMode.all,
      }[_player.loopMode]!,
    );
  }

  /// Republie l'état après une modification de file.
  void _syncState() {
    playbackState.add(playbackState.value.copyWith(
      queueIndex: _player.currentIndex,
      shuffleMode: (_shuffleOn || _endless)
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    ));
  }

  AudioSource _toSource(MediaItem i) =>
      AudioSource.uri(Uri.parse(i.extras!['url'] as String), tag: i);

  // À appeler uniquement depuis une action sérialisée
  Future<void> _load(List<MediaItem> items, int index) async {
    _retryTimer?.cancel();
    _retries = 0;
    _resetListen();
    queue.add(items);
    mediaItem.add(items[index]);
    final src = ConcatenatingAudioSource(
      children: items.map(_toSource).toList(),
    );
    _source = src;
    await _player.setAudioSource(src, initialIndex: index);
  }

  // ---------- Lecture ----------

  Future<void> playQueue(List<MediaItem> items, int index,
      {bool shuffle = false}) async {
    if (items.isEmpty) return;
    await _serial<void>(() async {
      _endless = false;
      _fetchMore = null;
      if (shuffle) _shuffleOn = true;
      var list = items;
      var start = index;
      if (_shuffleOn) {
        final first = items[index];
        final rest = [...items]..removeAt(index);
        rest.shuffle();
        list = [first, ...rest];
        start = 0;
      }
      await _load(list, start);
    });
    _syncState();
    unawaited(_player.play()); // ne se termine qu'à la pause : ne pas attendre
  }

  Future<void> playEndless(
      List<MediaItem> first,
      Future<List<MediaItem>> Function() fetchMore,
      ) async {
    if (first.isEmpty) return;
    await _serial<void>(() async {
      _endless = true;
      _fetchMore = fetchMore;
      await _load(first, 0);
    });
    _syncState();
    unawaited(_player.play());
  }

  /// Joue immédiatement un titre : l'insère après le titre en cours et y saute.
  Future<void> playNow(MediaItem item) async {
    if (_source == null || queue.value.isEmpty) {
      await playQueue([item], 0);
      return;
    }
    await enqueue([item], next: true);
    final target = (_player.currentIndex ?? -1) + 1;
    await _player.seek(Duration.zero, index: target);
    unawaited(_player.play());
  }

  // ---------- File d'attente ----------

  Future<void> enqueue(List<MediaItem> items, {bool next = false}) async {
    if (items.isEmpty) return;
    if (_source == null || queue.value.isEmpty) {
      await playQueue(items, 0);
      return;
    }
    await _serial<void>(() async {
      final src = _source;
      if (src == null) return;
      final q = queue.value;
      final cur = _player.currentIndex ?? -1;
      final at = next ? (cur + 1).clamp(0, q.length).toInt() : q.length;
      await src.insertAll(at, items.map(_toSource).toList());
      queue.add([...q]..insertAll(at, items));
      _syncState();
    });
  }

  @override
  Future<void> removeQueueItemAt(int index) => _serial<void>(() async {
    final src = _source;
    final q = queue.value;
    if (src == null || index < 0 || index >= q.length) return;
    if (q.length == 1) {
      await _stopInternal();
      return;
    }
    await src.removeAt(index);
    queue.add([...q]..removeAt(index));
    _syncState();
  });

  /// Déplace un titre (index « final » : déjà ajusté pour ReorderableListView).
  Future<void> moveQueueItem(int from, int to) => _serial<void>(() async {
    final src = _source;
    final q = queue.value;
    if (src == null || from == to) return;
    if (from < 0 || to < 0 || from >= q.length || to >= q.length) return;
    await src.move(from, to);
    final list = [...q];
    list.insert(to, list.removeAt(from));
    queue.add(list);
    _syncState();
  });

  // ---------- Lecture aléatoire globale (rechargement par lots) ----------

  Future<void> _maybeRefill(int index) async {
    final src = _source;
    final fetch = _fetchMore;
    if (!_endless || _refilling || src == null || fetch == null) return;
    if (index < src.length - _refillThreshold) return;

    _refilling = true;
    try {
      final more = await fetch(); // réseau : hors du verrou
      await _serial<void>(() async {
        if (!_endless || !identical(src, _source)) return;
        final existing = queue.value.map((m) => m.id).toSet();
        final fresh = more.where((m) => !existing.contains(m.id)).toList();
        if (fresh.isNotEmpty) {
          await src.addAll(fresh.map(_toSource).toList());
          queue.add([...queue.value, ...fresh]);
        }
        final cur = _player.currentIndex ?? 0;
        if (cur > _trimAfter) {
          final n = cur - _keepBehind;
          await src.removeRange(0, n);
          queue.add(queue.value.sublist(n));
        }
        _syncState();
      });
    } catch (_) {
      // Réseau coupé : nouvelle tentative au prochain changement de titre
    } finally {
      _refilling = false;
    }
  }

  // ---------- Contrôles standard ----------

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.seekToNext();

  @override
  Future<void> skipToPrevious() => _player.seekToPrevious();

  @override
  Future<void> skipToQueueItem(int index) =>
      _player.seek(Duration.zero, index: index);

  Future<void> _shuffleUpcoming() async {
    final src = _source;
    if (src == null) return;
    final q = queue.value;
    final cur = _player.currentIndex ?? 0;
    if (cur + 1 >= q.length) return;
    final upcoming = q.sublist(cur + 1)..shuffle();
    await src.removeRange(cur + 1, q.length);
    await src.addAll(upcoming.map(_toSource).toList());
    queue.add([...q.sublist(0, cur + 1), ...upcoming]);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode == AudioServiceShuffleMode.all;
    if (_endless) {
      // Désactiver quitte la file infinie : on garde la file telle quelle
      if (!on) {
        _endless = false;
        _fetchMore = null;
      }
    } else {
      _shuffleOn = on;
      if (on) await _serial<void>(_shuffleUpcoming);
    }
    _syncState();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await _player.setLoopMode(const {
      AudioServiceRepeatMode.none: LoopMode.off,
      AudioServiceRepeatMode.one: LoopMode.one,
      AudioServiceRepeatMode.all: LoopMode.all,
      AudioServiceRepeatMode.group: LoopMode.all,
    }[repeatMode]!);
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  Future<void> _stopInternal() async {
    _retryTimer?.cancel();
    _retries = 0;
    _endless = false;
    _fetchMore = null;
    final last = _lastItem;
    if (last != null) _pushHistory(last);
    _lastItem = null;
    _resetListen();
    await _player.stop();
    _source = null;
    queue.add(const []);
    mediaItem.add(null);
    await super.stop();
  }

  /// Déplace un titre juste après celui en cours.
  Future<void> moveToPlayNext(int index) => _serial<void>(() async {
    final src = _source;
    final q = queue.value;
    final cur = _player.currentIndex;
    if (src == null || cur == null || index == cur) return;
    if (index < 0 || index >= q.length) return;
    // Avant le titre en cours, le retrait décale tout d'un cran : cible = cur
    final to = index > cur ? cur + 1 : cur;
    if (to == index) return;
    await src.move(index, to);
    final list = [...q];
    list.insert(to, list.removeAt(index));
    queue.add(list);
    _syncState();
  });

  @override
  Future<void> stop() => _serial<void>(_stopInternal);
}