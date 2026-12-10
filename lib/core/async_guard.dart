import 'dart:async';

import 'app_log.dart';

/// Runs [f] without awaiting it, and reports a failure instead of dropping it.
///
/// `unawaited(f)` throws the rejection away: it goes to the zone, nobody reads
/// it, and the person watches the action simply not happen. This keeps the
/// fire-and-forget shape and adds the one thing that was missing, a line naming
/// the site and the error.
///
/// [onFailed] is for the few failures a person has to hear about where they
/// happened. A log line is right for a volume that did not reach the backend;
/// it is useless for "I pressed a track and nothing played".
void gxUnawaited(
  Future<void> f,
  String site, {
  void Function(Object e)? onFailed,
}) {
  // The helper itself: this is the call that attaches the handler, so there is
  // nothing above it to report to.
  unawaited(f.then((_) {}, onError: (Object e) {
    unawaited(GxAppLog.write('$site: $e'));
    onFailed?.call(e);
  }));
}
