/// The rows a filter matches, produced as the list asks for them.
///
/// A search box used to build the whole list of matching row indices on every
/// keystroke: 5,000 ints for a broad query, built before a single row was
/// drawn, and thrown away when the next letter arrived. Here the count is
/// known up front - a list needs it - but the indices are found only as far as
/// something asks for them, and the scan resumes where it stopped.
class GxHitList {
  GxHitList(this.rows, this.matches);

  /// How many rows the filter is choosing between.
  final int rows;

  /// Whether row [i] matches. Called once per row for [length], and again only
  /// for the rows the scan walks to find the indices that are asked for.
  final bool Function(int) matches;

  final List<int> _found = [];
  int _next = 0;

  /// How many rows have been tested. Read by the tests that guard what a
  /// keystroke costs.
  int scanned = 0;

  /// How many row indices have been kept so far.
  int get materialized => _found.length;

  int? _length;

  /// The number of matches. Counting tests every row and keeps no index, so it
  /// is cheap: the rows compare strings that are already folded.
  int get length {
    final known = _length;
    if (known != null) return known;
    var n = 0;
    for (var i = 0; i < rows; i++) {
      scanned++;
      if (matches(i)) n++;
    }
    return _length = n;
  }

  /// The index of the [k]th match, scanning forward from wherever the last
  /// request stopped.
  int operator [](int k) {
    while (_found.length <= k) {
      final before = _found.length;
      for (var i = _next; i < rows; i++) {
        scanned++;
        if (matches(i)) {
          _found.add(i);
          _next = i + 1;
          break;
        }
      }
      if (_found.length == before) {
        throw RangeError('GxHitList: no hit at $k of $length');
      }
    }
    return _found[k];
  }

  /// The sum of [weight] over the matches, for a header that shows the total
  /// length of what the filter found. Keeps no index either.
  int weightTotal(int Function(int) weight) {
    var sum = 0;
    for (var i = 0; i < rows; i++) {
      if (matches(i)) sum += weight(i);
    }
    return sum;
  }
}
