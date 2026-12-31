import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/strings.dart';
import 'theme.dart';

/// The app's own card: what it is, which build this is, what it ships under, and
/// where it comes from.
///
/// One widget for the whole app. The version it shows is the one the tray menu's
/// footer shows, from the same source (pubspec.yaml, by way of the runner), so
/// the two can never disagree.
Future<void> showGxAbout(BuildContext context, GxPalette palette) =>
    showDialog<void>(
      context: context,
      builder: (_) => GxAboutDialog(palette: palette),
    );

class GxAboutDialog extends StatelessWidget {
  const GxAboutDialog({super.key, required this.palette});

  final GxPalette palette;

  @override
  Widget build(BuildContext context) {
    final label = TextStyle(color: palette.quietText, fontSize: 12);
    final value = TextStyle(color: palette.text, fontSize: 12.5);
    return Dialog(
      backgroundColor: palette.panelBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.graphic_eq, color: palette.accentText, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    gxAppName,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _line(
                tr('Version'),
                FutureBuilder<String>(
                  future: gxAppVersion(),
                  builder: (context, snapshot) {
                    final version = snapshot.data ?? '';
                    return Text(
                      version.isEmpty ? '—' : version,
                      style: value,
                    );
                  },
                ),
                label,
              ),
              const SizedBox(height: 8),
              _line(tr('License'), Text(gxLicenseName, style: value), label),
              const SizedBox(height: 14),
              // One link out, to the site root, labelled plainly as the site.
              // No privacy or terms row: there is no page to send anyone to,
              // and a row that goes nowhere is worse than no row.
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  key: const ValueKey('about-website'),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accentText,
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () => gxOpenUrl(gxWebsiteUrl),
                  child: Text(
                    '${tr('Website')}: $gxWebsiteUrl',
                    style: TextStyle(
                      color: palette.accentText,
                      fontSize: 12,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(tr('Close'), style: value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(String title, Widget value, TextStyle labelStyle) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: 76, child: Text(title, style: labelStyle)),
      Expanded(child: value),
    ],
  );
}
