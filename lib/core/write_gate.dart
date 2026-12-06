import 'package:flutter/foundation.dart';

/// A store writes through a gate. While anything holds the gate (a load or a
/// restore still in flight) the store's state is not the saved state yet, and
/// a write would replace a good file with a partial or empty one. The rule
/// lives here, once, so every caller (debounce, lifecycle flush, dispose,
/// whatever comes next) inherits it.
mixin GxWriteGate {
  final Set<String> _holds = {};

  /// Name what is not ready, e.g. 'loading' or 'restoring'.
  void hold(String why) => _holds.add(why);
  void release(String why) => _holds.remove(why);

  /// The reasons writes are refused right now. Empty means open.
  Set<String> get holds => Set.unmodifiable(_holds);
  bool get open => _holds.isEmpty;

  /// Call at the top of save(). False means refuse, and the refusal is logged.
  @protected
  bool admitWrite(String what) {
    if (_holds.isEmpty) return true;
    debugPrint('SAVE refused: $what is not ready (${_holds.join(', ')})');
    return false;
  }
}
