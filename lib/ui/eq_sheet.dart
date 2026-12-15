import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';

import '../core/audio_engine.dart';
import '../core/equalizer.dart';
import 'gx_button.dart';
import 'theme.dart';

/// Winamp-style 10-band equalizer sheet.
class GxEqSheet extends StatefulWidget {
  final AudioEngine engine;
  final GxPalette palette;
  final VoidCallback onChanged;

  const GxEqSheet({
    super.key,
    required this.engine,
    required this.palette,
    required this.onChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required AudioEngine engine,
    required GxPalette palette,
    required VoidCallback onChanged,
  }) {
    return showGxSheet(
      context: context,
      palette: palette,
      isScrollControlled: true,
      backgroundColor: palette.panelBg,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: GxEqSheet(
          engine: engine,
          palette: palette,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  State<GxEqSheet> createState() => _GxEqSheetState();
}

class _GxEqSheetState extends State<GxEqSheet> {
  GxEq get eq => widget.engine.eq;
  GxPalette get p => widget.palette;

  static const _labels = [
    '60',
    '170',
    '310',
    '600',
    '1K',
    '3K',
    '6K',
    '12K',
    '14K',
    '16K',
  ];

  void _apply() {
    setState(() {});
    widget.engine.applyEq();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    // The sheet is built by the navigator, above the page that opened it, so it
    // inherits neither a traversal group nor an ordered policy: without this the
    // numbers below place nothing.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    tr('Equalizer'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  tr(eq.enabled ? 'On' : 'Off'),
                  style: TextStyle(
                    color: eq.enabled
                        ? p.accentText
                        : p.quietText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                GxFocusSlot(
                  slot: FocusSlots.eqEnabled,
                  child: Switch(
                  value: eq.enabled,
                  activeTrackColor: p.accent,
                  onChanged: (v) {
                    eq.enabled = v;
                    _apply();
                  },
                ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, name) in GxEq.presets.keys.indexed)
                  GxFocusSlot(
                    slot: FocusSlots.eqPreset(i),
                    child: ActionChip(
                    label: Text(
                      // A preset name describes a sound, so it is copy.
                      tr(name),
                      style: const TextStyle(fontSize: 11),
                    ),
                    backgroundColor: p.windowBg,
                    side: BorderSide(color: p.border),
                    onPressed: () {
                      eq.applyPreset(name);
                      eq.enabled = true;
                      _apply();
                    },
                  ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            // One unit for the whole vertical axis, centred over it. Each band
            // draws a bare number; repeating "dB" on ten sliders is noise, and
            // leaving the numbers unitless makes the reader guess what they
            // measure. At either end it sat over one band and read as that
            // band's unit; centred, it belongs to the column it names. The
            // frame is the axis's own left-to-right one, so it stays centred
            // when the interface mirrors.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                children: [
                  const Spacer(),
                  Text(
                    'dB',
                    style: TextStyle(
                      fontSize: 9,
                      fontFamily: 'monospace',
                      color: p.quietText,
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
            // A breath between the unit and the numbers it names, so the label
            // reads as the head of the axis rather than as one more value.
            const SizedBox(height: 4),
            SizedBox(
              height: 190,
              // A frequency axis is physical: bass sits at the left and treble
              // at the right in every language. Left to the ambient direction
              // it mirrors in Arabic, and the preamp ends up under the treble.
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GxFocusSlot(
                      slot: FocusSlots.eqPreamp,
                      child: _PreampSlider(
                      value: eq.preampDb,
                      palette: p,
                      onChanged: (v) {
                        eq.preampDb = GxEq.clampDb(v);
                        _apply();
                      },
                    ),
                    ),
                    const VerticalDivider(width: 12),
                    for (var i = 0; i < GxEq.bandFreqs.length; i++)
                      Expanded(
                        child: GxFocusSlot(
                          slot: FocusSlots.eqBand(i),
                          child: _BandSlider(
                          label: _labels[i],
                          value: eq.bands[i],
                          palette: p,
                          onChanged: (v) {
                            eq.setBand(i, v);
                            eq.enabled = true;
                            _apply();
                          },
                        ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                GxFocusSlot(
                  slot: FocusSlots.eqReset,
                  child: TextButton.icon(
                  // Throws away the user's tuning, so it reads as destructive.
                  style: dangerButtonStyle(p),
                  onPressed: () {
                    eq.zero();
                    _apply();
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(tr('Reset')),
                ),
                ),
                // The ten values used to be printed a second time here, as
                // "0.0  0.0  ... dB", one decimal each, while each slider draws
                // its own value above it with no decimals. The same measurement
                // in two places and two precisions is how a person learns not to
                // trust either; the slider's own label is the one that moves
                // with the band.
                const Spacer(),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _BandSlider extends StatelessWidget {
  final String label;
  final double value;
  final GxPalette palette;
  final ValueChanged<double> onChanged;

  const _BandSlider({
    required this.label,
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value.toStringAsFixed(0),
          style: TextStyle(
            fontSize: 9,
            fontFamily: 'monospace',
            color: value == 0
                ? palette.quietText
                : palette.accentText,
          ),
        ),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 2,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: value,
                min: GxEq.minDb,
                max: GxEq.maxDb,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontFamily: 'monospace',
            color: palette.text.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }
}

class _PreampSlider extends StatelessWidget {
  final double value;
  final GxPalette palette;
  final ValueChanged<double> onChanged;

  const _PreampSlider({
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      child: Column(
        children: [
          Text(
            value.toStringAsFixed(0),
            style: TextStyle(
              fontSize: 9,
              fontFamily: 'monospace',
              color: value == 0
                  ? palette.quietText
                  : palette.accentText,
            ),
          ),
          Expanded(
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: const SliderThemeData(
                  trackHeight: 2,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
                ),
                child: Slider(
                  value: value,
                  min: GxEq.minDb,
                  max: GxEq.maxDb,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          Text(
            tr('PRE'),
            style: TextStyle(
              fontSize: 9,
              fontFamily: 'monospace',
              color: palette.text.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}
