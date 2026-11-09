import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/history_db.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';

const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];
const _monthLetters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
const _weekdays = [
  'dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi',
];

String fmtTime(int secs) {
  final h = secs ~/ 3600;
  final m = (secs % 3600) ~/ 60;
  if (h == 0) return '$m min';
  return '$h h ${m.toString().padLeft(2, '0')}';
}

String playsLabel(int n) => n == 1 ? '1 écoute' : '$n écoutes';

/// Texte blanc (ou blanc atténué) sur les cartes colorées.
TextStyle _w(TextStyle? base, {FontWeight? weight, bool dim = false}) =>
    (base ?? const TextStyle()).copyWith(
      color: dim ? Colors.white70 : Colors.white,
      fontWeight: weight,
    );

class RecapScreen extends StatefulWidget {
  const RecapScreen({super.key});

  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> {
  late final HistoryDb _history;
  List<int>? _years;
  int? _year;
  Future<YearRecap>? _future;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _history = context.read<AppState>().history!;
    _loadYears();
  }

  Future<void> _loadYears() async {
    try {
      final ys = await _history.years();
      if (!mounted) return;
      setState(() {
        _years = ys;
        _year = ys.first; // année la plus récente avec des écoutes
        _future = _history.yearRecap(ys.first);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _select(int y) {
    if (y == _year) return;
    setState(() {
      _year = y;
      _future = _history.yearRecap(y);
    });
  }

  @override
  Widget build(BuildContext context) {
    final years = _years;
    return Scaffold(
      appBar: AppBar(
        title: Text(_year == null ? 'Récapitulatif' : 'Récapitulatif $_year'),
      ),
      body: SafeArea(
        top: false,
        child: _error != null
            ? Center(child: Text('Erreur : $_error'))
            : years == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
          children: [
            SizedBox(
              height: 56,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: years.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ChoiceChip(
                  label: Text('${years[i]}'),
                  selected: years[i] == _year,
                  onSelected: (_) => _select(years[i]),
                ),
              ),
            ),
            Expanded(
              child: FutureBody<YearRecap>(
                future: _future!,
                onRetry: () =>
                    setState(() => _future = _history.yearRecap(_year!)),
                // La clé remet les cartes sur la première page à chaque année
                builder: (context, r) =>
                    _WrappedPages(key: ValueKey(r.year), recap: r),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WrappedPages extends StatefulWidget {
  const _WrappedPages({super.key, required this.recap});
  final YearRecap recap;

  @override
  State<_WrappedPages> createState() => _WrappedPagesState();
}

class _WrappedPagesState extends State<_WrappedPages> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recap;
    if (r.plays == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Aucune écoute enregistrée en ${r.year}.\n'
                'Un morceau est compté après 1 minute de lecture.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final pages = <Widget>[
      _SummaryPage(recap: r),
      if (r.topArtists.isNotEmpty) _ArtistsPage(recap: r),
      if (r.topSongs.isNotEmpty) _SongsPage(recap: r),
      if (r.topAlbums.isNotEmpty) _AlbumsPage(recap: r),
      _HabitsPage(recap: r),
    ];

    return Column(
      children: [
        Expanded(
          child: PageView(
            controller: _controller,
            onPageChanged: (i) => setState(() => _page = i),
            children: pages,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 20 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == _page ? Colors.white : Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ======================= Cartes =======================

class _Card extends StatelessWidget {
  const _Card({required this.colors, required this.child});
  final List<Color> colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight - 48),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryPage extends StatelessWidget {
  const _SummaryPage({required this.recap});
  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = recap;
    final hours = r.seconds ~/ 3600;
    return _Card(
      colors: const [Color(0xFF6A11CB), Color(0xFF2575FC)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Votre année musicale', style: _w(t.titleMedium, dim: true)),
          Text('${r.year}', style: _w(t.displayLarge, weight: FontWeight.w800)),
          const SizedBox(height: 28),
          Text('Vous avez écouté', style: _w(t.bodyLarge, dim: true)),
          Text(fmtTime(r.seconds),
              style: _w(t.displayMedium, weight: FontWeight.w800)),
          Text(
            hours >= 48
                ? 'de musique, soit environ ${(hours / 24).toStringAsFixed(1)} jours (estimation)'
                : 'de musique (estimation)',
            style: _w(t.bodyMedium, dim: true),
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 32,
            runSpacing: 20,
            children: [
              _Stat('${r.plays}', 'écoutes'),
              _Stat('${r.distinctSongs}', 'morceaux différents'),
              _Stat('${r.distinctArtists}', 'artistes différents'),
              _Stat('${r.discoveries}', 'découvertes'),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArtistsPage extends StatelessWidget {
  const _ArtistsPage({required this.recap});
  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final artists = recap.topArtists;
    return _Card(
      colors: const [Color(0xFFFF512F), Color(0xFFDD2476)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Votre artiste de l’année', style: _w(t.titleMedium, dim: true)),
          const SizedBox(height: 16),
          _Hero(entry: artists.first, icon: Icons.person),
          if (artists.length > 1) ...[
            const SizedBox(height: 24),
            Text('Votre top', style: _w(t.titleMedium, dim: true)),
            for (var i = 0; i < artists.length; i++)
              _RankRow(rank: i + 1, entry: artists[i], showSubtitle: false),
          ],
        ],
      ),
    );
  }
}

class _SongsPage extends StatelessWidget {
  const _SongsPage({required this.recap});
  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final songs = recap.topSongs;
    return _Card(
      colors: const [Color(0xFF0F9B8E), Color(0xFF1E5F74)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Votre morceau de l’année', style: _w(t.titleMedium, dim: true)),
          const SizedBox(height: 16),
          _Hero(entry: songs.first),
          if (songs.length > 1) ...[
            const SizedBox(height: 24),
            Text('Votre top', style: _w(t.titleMedium, dim: true)),
            for (var i = 0; i < songs.length; i++)
              _RankRow(rank: i + 1, entry: songs[i]),
          ],
        ],
      ),
    );
  }
}

class _AlbumsPage extends StatelessWidget {
  const _AlbumsPage({required this.recap});
  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final albums = recap.topAlbums;
    return _Card(
      colors: const [Color(0xFFB24592), Color(0xFFF15F79)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Votre album de l’année', style: _w(t.titleMedium, dim: true)),
          const SizedBox(height: 16),
          _Hero(entry: albums.first),
          if (albums.length > 1) ...[
            const SizedBox(height: 24),
            Text('Votre top', style: _w(t.titleMedium, dim: true)),
            for (var i = 0; i < albums.length; i++)
              _RankRow(rank: i + 1, entry: albums[i]),
          ],
        ],
      ),
    );
  }
}

class _HabitsPage extends StatelessWidget {
  const _HabitsPage({required this.recap});
  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = recap;

    var bestMonth = -1;
    var bestValue = 0;
    for (var i = 0; i < r.secondsByMonth.length; i++) {
      if (r.secondsByMonth[i] > bestValue) {
        bestValue = r.secondsByMonth[i];
        bestMonth = i;
      }
    }
    final day = r.topDay?.split('-');

    return _Card(
      colors: const [Color(0xFF373B44), Color(0xFF4286F4)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Vos habitudes', style: _w(t.titleMedium, dim: true)),
          const SizedBox(height: 16),
          _MonthChart(seconds: r.secondsByMonth),
          const SizedBox(height: 24),
          if (bestMonth >= 0)
            _FactRow(
              icon: Icons.calendar_month,
              label: 'Mois le plus actif',
              value: '${_months[bestMonth]} · ${fmtTime(bestValue)}',
            ),
          if (r.topHour != null)
            _FactRow(
              icon: Icons.schedule,
              label: 'Heure favorite',
              value: '${r.topHour} h – ${(r.topHour! + 1) % 24} h',
            ),
          if (r.topWeekday != null)
            _FactRow(
              icon: Icons.today,
              label: 'Jour de la semaine favori',
              value: _weekdays[r.topWeekday!],
            ),
          if (day != null && day.length == 3)
            _FactRow(
              icon: Icons.emoji_events_outlined,
              label: 'Jour record',
              value: '${day[2]}/${day[1]}/${day[0]} · ${playsLabel(r.topDayPlays)} '
                  '(${fmtTime(r.topDaySeconds)})',
            ),
          const SizedBox(height: 16),
          Text(
            'Le temps d’écoute est une estimation : chaque écoute (1 min minimum) '
                'compte pour la durée complète du morceau.',
            style: _w(t.bodySmall, dim: true),
          ),
        ],
      ),
    );
  }
}

// ======================= Éléments =======================

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: _w(t.headlineMedium, weight: FontWeight.w700)),
        Text(label, style: _w(t.bodySmall, dim: true)),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.entry, this.icon = Icons.album});
  final RecapEntry entry;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CoverArt(
          id: entry.coverArt,
          label: entry.title,
          size: 150,
          px: 400,
          radius: 16,
          icon: icon,
        ),
        const SizedBox(height: 16),
        Text(
          entry.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _w(t.headlineMedium, weight: FontWeight.w800),
        ),
        if (entry.subtitle.isNotEmpty)
          Text(entry.subtitle, style: _w(t.bodyLarge, dim: true)),
        Text('${playsLabel(entry.plays)} · ${fmtTime(entry.seconds)}',
            style: _w(t.bodyMedium, dim: true)),
      ],
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.entry,
    this.showSubtitle = true,
  });
  final int rank;
  final RecapEntry entry;
  final bool showSubtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final sub = [
      if (showSubtitle && entry.subtitle.isNotEmpty) entry.subtitle,
      playsLabel(entry.plays),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text('$rank',
                textAlign: TextAlign.center,
                style: _w(t.titleMedium, weight: FontWeight.w700)),
          ),
          CoverArt(id: entry.coverArt, label: entry.title, size: 48, px: 150),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _w(t.bodyLarge, weight: FontWeight.w600)),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _w(t.bodySmall, dim: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.seconds});
  final List<int> seconds;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final maxV = seconds.fold<int>(0, (a, b) => a > b ? a : b);
    return SizedBox(
      height: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: maxV == 0 ? 3 : 3 + 90 * (seconds[i] / maxV),
                      decoration: BoxDecoration(
                        color: seconds[i] == maxV && maxV > 0
                            ? Colors.white
                            : Colors.white54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(_monthLetters[i],
                        textAlign: TextAlign.center,
                        style: _w(t.bodySmall, dim: true)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: Colors.white70),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: _w(t.bodySmall, dim: true)),
                Text(value, style: _w(t.bodyLarge, weight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}