import 'package:flutter/services.dart';

/// The app's own facts, in one place.
///
/// The name, the site and the licence are written here once. The version is not
/// written here at all: it is pubspec.yaml's `version:` line, which Flutter's
/// Windows build hands to the runner, and the runner answers it over this
/// channel - the same string the tray menu's footer draws, from the same source,
/// so an About that said one version while the menu said another cannot happen.
const String gxAppName = 'GexoPlayer';
const String gxWebsiteUrl = 'https://gexogate.com';
const String gxLicenseName = 'GPL-3.0';

/// The other end of the "gexo/app" channel in windows/runner/flutter_window.cpp.
const MethodChannel gxAppChannel = MethodChannel('gexo/app');

/// The version the running build was made from, or an empty string on a build
/// that has no runner to ask.
Future<String> gxAppVersion() async {
  try {
    final version = await gxAppChannel.invokeMethod<String>('version');
    return version ?? '';
  } catch (_) {
    // A channel that is not there is a build without a runner, not a fault to
    // report: the card shows a dash where the number would be.
    return '';
  }
}

/// Hands a URL to the shell, which is what "the website" means on a desktop.
/// False when the runner could not open it, so the card can say so instead of
/// looking like a link that did nothing.
Future<bool> gxOpenUrl(String url) async {
  try {
    final opened =
        await gxAppChannel.invokeMethod<bool>('open', {'url': url});
    return opened ?? false;
  } catch (_) {
    return false;
  }
}
