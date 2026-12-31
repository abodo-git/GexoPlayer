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
    // error carries nothing: a channel with no runner behind it is a build that
    // has no version to give, and the card shows a dash where the number would
    // be - there is nothing here a reader of the log could act on.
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
    // error carries nothing: a shell that will not take a URL is the same answer
    // as one that refused it, and the card does not claim the browser opened.
    return false;
  }
}
