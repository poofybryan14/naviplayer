import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';

/// Reconstruit avec la position de lecture, mais seulement quand l'app est
/// au premier plan : aucun minuteur actif écran éteint.
class PositionBuilder extends StatefulWidget {
  const PositionBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, Duration position) builder;

  @override
  State<PositionBuilder> createState() => _PositionBuilderState();
}

class _PositionBuilderState extends State<PositionBuilder>
    with WidgetsBindingObserver {
  StreamSubscription<Duration>? _sub;
  Duration _pos = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  void _subscribe() {
    _sub ??= AudioService.position.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
  }

  void _unsubscribe() {
    _sub?.cancel();
    _sub = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _subscribe();
    } else {
      _unsubscribe();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unsubscribe();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _pos);
}