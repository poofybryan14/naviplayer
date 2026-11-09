import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'position_builder.dart';

class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.handler});
  final AudioHandler handler;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  String _fmt(Duration d) {
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inMinutes}:$s';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: widget.handler.mediaItem,
      builder: (context, itemSnap) {
        final total = itemSnap.data?.duration ?? Duration.zero;
        final maxMs = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;

        return PositionBuilder(
          builder: (context, pos) {
            final value =
            (_drag ?? pos.inMilliseconds.toDouble()).clamp(0.0, maxMs).toDouble();
            return Column(
              children: [
                Slider(
                  value: value,
                  max: maxMs,
                  onChanged: (v) => setState(() => _drag = v),
                  onChangeEnd: (v) {
                    widget.handler.seek(Duration(milliseconds: v.round()));
                    setState(() => _drag = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(Duration(milliseconds: value.round()))),
                      Text(_fmt(total)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}