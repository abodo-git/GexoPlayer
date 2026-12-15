import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'gx_button.dart';

import '../core/strings.dart';

/// What the right-hand readout says before the length is known.
///
/// Not 0:00: a length nobody has measured yet is not a length of zero, and the
/// difference is visible on every track start.
const gxUnknownTime = '--:--';

/// "3:20", "1:02:03", "-0:12". One formatter for every time readout, so the
/// player and the now-playing page cannot disagree about how a duration reads.
String fmtTime(Duration d) {
  final sign = d.isNegative ? '-' : '';
  final a = d.abs();
  final h = a.inHours;
  final m = a.inMinutes % 60;
  final sec = (a.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0
      ? '$sign$h:${m.toString().padLeft(2, '0')}:$sec'
      : '$sign$m:$sec';
}

/// The seek control, shared by the player and the now-playing page.
///
/// A drag previews where it will land and seeks exactly once, when the finger
/// comes up. Before this, both screens called `seek` on every tick of the
/// drag, so one flick sent dozens of seeks to the engine and the readout kept
/// showing the old position while the audio was somewhere else.
///
/// Three things make a drag feel like one gesture rather than a stream:
/// the engine's position cannot move the thumb while a drag is live, the
/// destination is held after release until the engine reports it is there,
/// and an unknown duration leaves the control disabled instead of dividing by
/// zero and handing out a thumb that does nothing.
class GxSeekSlider extends StatefulWidget {
  const GxSeekSlider({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.label,
    this.trackPath,
    this.showRemaining = false,
    this.onToggleRemaining,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.sliderKey,
  });

  /// The current track's path, if supplied by the player.
  final String? trackPath;

  /// The engine's position. Ignored while a drag or a hold is live.
  final Duration position;

  /// Zero or negative means the length is not known yet.
  final Duration duration;

  /// Called once per gesture, on release, with the value under the thumb.
  final ValueChanged<Duration> onSeek;

  /// Builds one time readout. [preview] is true while the value on screen is
  /// the drag destination rather than the engine's own position.
  final Widget Function(String text, bool preview) label;

  /// The right-hand readout counts down instead of showing the length.
  final bool showRemaining;

  /// Tapping the right-hand readout flips [showRemaining]. Null leaves it a
  /// plain label.
  final VoidCallback? onToggleRemaining;

  final EdgeInsets padding;
  final Key? sliderKey;

  @override
  State<GxSeekSlider> createState() => GxSeekSliderState();
}

class GxSeekSliderState extends State<GxSeekSlider> {
  /// How close the engine's report has to be to the destination before the
  /// hold lets go. A frame or two of the old position would otherwise snap the
  /// thumb back to where the drag started.
  ///
  /// PROVISIONAL: chosen against a fake backend that ticks at test speed.
  /// First thing to check on a real device - a scrubber that flickers or holds
  /// too long is what a person notices first and what a test cannot catch.
  static const Duration tolerance = Duration(milliseconds: 750);

  /// Longest a hold survives without the engine agreeing, so a seek that never
  /// lands cannot leave the readout lying. PROVISIONAL, same as [tolerance].
  static const Duration holdFor = Duration(milliseconds: 1500);

  /// The drag destination while the finger is down.
  Duration? _scrub;

  /// The destination after release, held until the engine reports it.
  Duration? _held;
  Timer? _holdTimer;

  @override
  void didUpdateWidget(covariant GxSeekSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackPath != oldWidget.trackPath || !_known) {
      // A preview and a held destination both belong to the old timeline.
      // Ignore the old drag's remaining updates until a new gesture starts.
      _scrub = null;
      _release();
      return;
    }
    final held = _held;
    if (held == null) return;
    if (widget.duration != oldWidget.duration ||
        (widget.position - held).abs() <= tolerance) {
      _release();
    }
  }

  void _release() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _held = null;
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  bool get _known => widget.duration > Duration.zero;

  Duration get _shown {
    // Nothing on this row is measured until the length arrives, so there is
    // nothing to show: the readouts say so themselves. The value here only
    // feeds the slider and the right-hand label, both of which are guarded by
    // [_known] first.
    if (!_known) return Duration.zero;
    final d = _scrub ?? _held ?? widget.position;
    final ms = d.inMilliseconds;
    return Duration(milliseconds: ms.clamp(0, widget.duration.inMilliseconds));
  }

  void _start(double v) {
    _release();
    setState(() => _scrub = Duration(milliseconds: v.round()));
  }

  void _move(double v) {
    if (_scrub == null) return;
    setState(() => _scrub = Duration(milliseconds: v.round()));
  }

  void _end(double v) {
    if (_scrub == null) return;
    final target = Duration(milliseconds: v.round());
    setState(() {
      _scrub = null;
      _held = target;
    });
    _holdTimer?.cancel();
    _holdTimer = Timer(holdFor, () {
      if (!mounted) return;
      setState(_release);
    });
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final preview = _scrub != null;
    final right = widget.showRemaining
        ? -(widget.duration - shown)
        : widget.duration;
    // An unknown length is not a length of zero. On every track start the
    // right-hand readout used to say 0:00 until mpv answered, which reads as a
    // file with no length rather than as one not measured yet.
    final rightText = _known ? fmtTime(right) : gxUnknownTime;
    // The left-hand readout follows the same rule. Until the file answers,
    // nothing on this row has been measured - an idle player is not a
    // measurement of zero - so it says --:-- too instead of claiming 0:00.
    final leftText = _known ? fmtTime(shown) : gxUnknownTime;
    final maxMs = _known ? widget.duration.inMilliseconds.toDouble() : 1.0;
    final accent = Theme.of(context).colorScheme.primary;
    // A timeline is physical: it runs left to right and the playhead moves
    // right as time passes, in every language. The pin belongs here, in the
    // control that is the timeline, not at each screen that shows it - a pin
    // at one call site leaves the next screen free to mirror it.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: widget.padding,
        child: Column(
          children: [
            // Pinned to the theme's primary rather than left to the slider's
            // own resolution, so the seek track cannot end up a different
            // colour from the volume slider on the same screen.
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: accent,
                thumbColor: accent,
                overlayColor: accent.withValues(alpha: 0.12),
              ),
              // Keyed on whether the length is known. A Slider that is first
              // built disabled (length unknown) and later enabled keeps
              // painting its disabled colours on this Flutter version - grey
              // track, grey thumb - while happily accepting drags. A fresh
              // element on the state change is the workaround; measured: the
              // track went from 108,100,116 to the accent 150,113,255.
              child: KeyedSubtree(
                key: ValueKey<bool>(_known),
                child: Listener(
                  onPointerCancel: (_) {
                    // Material ends a cancelled pointer gesture through the
                    // same callback as a release. Drop its preview before
                    // that callback can commit a seek.
                    if (_scrub != null) setState(() => _scrub = null);
                  },
                  child: Slider(
                    key: widget.sliderKey,
                    value: _known ? shown.inMilliseconds.toDouble() : 0,
                    max: maxMs,
                    semanticFormatterCallback: (v) => _known
                        ? '${tr('Position')} ${fmtTime(Duration(milliseconds: v.round()))}'
                        : tr('Position unknown'),
                    onChangeStart: _known ? _start : null,
                    onChanged: _known ? _move : null,
                    onChangeEnd: _known ? _end : null,
                  ),
                ),
              ),
            ),
            // Each readout may take up to half the row and shrinks to fit
            // rather than overflowing. The two used to share the row with a
            // Spacer between them, which had slack while both read 0:00 and
            // none once both read --:--: at a 2x text scale the row ran 15
            // pixels past a 360-wide window. The labels keep their edges and
            // give up a few percent of their size only when they must.
            Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: widget.label(leftText, preview),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: widget.onToggleRemaining == null
                        ? widget.label(rightText, false)
                        : MergeSemantics(
                            child: GxTapTarget(
                              key: const ValueKey('remaining-toggle'),
                              slot: FocusSlots.playerControlRemaining,
                              onTap: widget.onToggleRemaining!,
                              child: Semantics(
                                label: widget.showRemaining
                                    ? tr('Show total time')
                                    : tr('Show remaining time'),
                                value: rightText,
                                button: true,
                                excludeSemantics: true,
                                child: widget.label(rightText, false),
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
