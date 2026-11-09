import 'package:flutter/material.dart';

import '../services/cover_cache.dart';

class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.id,
    this.label,
    this.size,
    this.px = 300, // largeur de décodage en mémoire (pas de téléchargement)
    this.radius = 8,
    this.icon = Icons.album,
  });

  final String? id;
  final String? label; // nom de l'album/artiste : initiales du fallback
  final double? size; // null = prend la place disponible
  final int px;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final file = id == null ? null : CoverCache.instance.fileIfCached(id!);
    final fallback = _Fallback(label: label, icon: icon, size: size);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: file == null
          ? fallback
          : Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: px, // décode à la taille utile : peu de RAM
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.label, required this.icon, required this.size});
  final String? label;
  final IconData icon;
  final double? size;

  String get _initials {
    final words = (label ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    String first(String w) => String.fromCharCode(w.runes.first).toUpperCase();
    return words.length == 1 ? first(words[0]) : first(words[0]) + first(words[1]);
  }

  Color get _bg {
    final h = (label ?? '').codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
    return HSLColor.fromAHSL(1, (h % 360).toDouble(), 0.35, 0.25).toColor();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      color: _bg,
      alignment: Alignment.center,
      child: FractionallySizedBox(
        widthFactor: 0.5,
        heightFactor: 0.5,
        child: FittedBox(
          child: _initials.isEmpty
              ? Icon(icon, color: Colors.white54)
              : Text(
            _initials,
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}