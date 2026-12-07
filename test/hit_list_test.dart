import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/hit_list.dart';

/// The other half of the search defect: the picker built the whole list of
/// matching row indices per keystroke before drawing a row. These are counts,
/// so they cannot go green on a fast machine or red on a slow one.
void main() {
  const rows = 5000;
  bool even(int i) => i.isEven;

  test('counting matches keeps no index', () {
    final hits = GxHitList(rows, even);
    expect(hits.length, 2500);
    expect(hits.scanned, rows, reason: 'the count did not test every row');
    expect(hits.materialized, 0,
        reason: 'counting matches kept ${hits.materialized} row indices');

    // The old shape, for contrast: the list was built before anything asked.
    final oldShape = <int>[for (var i = 0; i < rows; i++) if (even(i)) i];
    expect(oldShape, hasLength(2500));
  });

  test('row indices appear only as far as the viewport asks', () {
    final hits = GxHitList(rows, even);
    // A screenful of rows: the picker's sheet shows about this many.
    for (var k = 0; k < 20; k++) {
      expect(hits[k], k * 2);
    }
    expect(hits.materialized, 20,
        reason: 'twenty visible rows materialised ${hits.materialized}');
    expect(hits.scanned, lessThan(rows), reason: 'the scan walked every row');
    // One more row costs one more index, not a rebuild.
    expect(hits[20], 40);
    expect(hits.materialized, 21);
  });

  test('the last hit is still reachable, and the count is honest', () {
    final hits = GxHitList(rows, even);
    expect(hits.length, 2500);
    expect(hits[2499], 4998);
    expect(() => hits[2500], throwsRangeError);
  });

  test('the total duration follows the filter without building the list', () {
    final hits = GxHitList(rows, (i) => i % 1000 == 0);
    final total = hits.weightTotal((i) => i);
    expect(total, 0 + 1000 + 2000 + 3000 + 4000);
    expect(hits.materialized, 0);
  });

  test('the control: an empty filter matches every row and still lists none',
      () {
    // The picker with an empty query matches everything. That is the case that
    // used to build a 5,000-int list on the first frame.
    final hits = GxHitList(rows, (_) => true);
    expect(hits.length, rows);
    expect(hits.materialized, 0);
    expect(hits[0], 0);
    expect(hits.materialized, 1);
  });
}
