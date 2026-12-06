import 'dart:async';

import 'package:flutter/material.dart';

import '../core/strings.dart';

import '../core/audio_engine.dart';
import 'theme.dart';

/// Scrolling history of the real output peak level. This is a loudness
/// meter, not a frequency spectrum: it shows how loud the last couple of
/// seconds were. Shows nothing when the backend cannot measure.
class GxLevelMeter extends StatefulWidget {
  final AudioEngine engine;
  final GxPalette palette;
  final Duration interval;
  const GxLevelMeter({
    super.key,
    required this.engine,
    required this.palette,
    this.interval = const Duration(milliseconds: 80),
  });

  @override
  State<GxLevelMeter> createState() => _GxLevelMeterState();
}

class _GxLevelMeterState extends State<GxLevelMeter> {
  static const bars = 48;
  final List<double> _hist = List<double>.filled(bars, 0.0, growable: true);
  Timer? _t;
  bool _busy = false;
  bool get hasData => _hist.any((v) => v > 0);

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(widget.interval, (_) => _poll());
  }

  Future<void> _poll() async {
    if (_busy || !mounted) return;
    _busy = true;
    try {
      final v = widget.engine.playing ? await widget.engine.level() : 0.0;
      if (!mounted) return;
      setState(() {
        _hist.removeAt(0);
        _hist.add(v ?? 0.0);
      });
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Level meter'),
      child: SizedBox(
        key: const ValueKey('level-meter'),
        height: 36,
        child: CustomPaint(
          size: const Size(double.infinity, 36),
          painter: _MeterPainter(List.of(_hist), widget.palette.accent),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  final List<double> hist;
  final Color color;
  _MeterPainter(this.hist, this.color);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width / hist.length;
    final paint = Paint()..color = color;
    for (var i = 0; i < hist.length; i++) {
      final h = (hist[i] * s.height).clamp(2.0, s.height).toDouble();
      final a = 0.35 + 0.65 * (i / hist.length);
      paint.color = color.withValues(alpha: a);
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * w + 1, (s.height - h) / 2, w - 2, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) => true;
}
