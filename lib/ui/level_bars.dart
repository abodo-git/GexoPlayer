import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/audio_level.dart';

/// Bars that follow the audio level.
///
/// They follow a level, not a spectrum: every bar is the same measurement shaped
/// across the width, because there is no PCM tap to feed an FFT. The shape comes
/// from [GxLevelMeter.bars], so the same level always draws the same picture.
class GxLevelBars extends StatefulWidget {
  const GxLevelBars({
    super.key,
    required this.level,
    this.bars = 14,
    this.height = 30,
    this.color,
    this.gap = 3,
    this.minBar = 2,
  });

  /// A level, 0..1. Subscribe to the engine's `level` stream, or hand a
  /// controller in a test.
  final Stream<double> level;
  final int bars;
  final double height;
  final Color? color;
  final double gap;

  /// The floor a bar keeps even at silence, so the strip reads as a meter at
  /// rest rather than as a gap in the layout.
  final double minBar;

  @override
  State<GxLevelBars> createState() => _GxLevelBarsState();
}

class _GxLevelBarsState extends State<GxLevelBars> {
  final GxLevelMeter _meter = GxLevelMeter();
  StreamSubscription<double>? _sub;
  List<double> _bars = const [];

  @override
  void initState() {
    super.initState();
    _bars = _meter.bars(widget.bars);
    _listen();
  }

  @override
  void didUpdateWidget(GxLevelBars old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level || old.bars != widget.bars) {
      _sub?.cancel();
      _listen();
    }
  }

  void _listen() {
    _sub = widget.level.listen((v) {
      if (!mounted) return;
      setState(() {
        // The stream carries a level the meter already smoothed; stepping it
        // again here would double the decay and make the bars lag the audio.
        _meter.step(_dbfsFor(v));
        _bars = _meter.bars(widget.bars);
      });
    });
  }

  /// The stream is 0..1 and the meter thinks in dBFS. Invert the mapping rather
  /// than keep a second copy of the scale.
  double _dbfsFor(double v) => gxLevelFloorDb * (1 - v.clamp(0.0, 1.0));

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colour = widget.color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: widget.height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _bars.length; i++) ...[
            if (i > 0) SizedBox(width: widget.gap),
            _bar(i, colour),
          ],
        ],
      ),
    );
  }

  Widget _bar(int i, Color colour) {
    final v = _bars[i].clamp(0.0, 1.0);
    final h = widget.minBar + (widget.height - widget.minBar) * v;
    return AnimatedContainer(
      key: ValueKey('level-bar-$i'),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      width: 4,
      height: h,
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.35 + 0.65 * v),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
