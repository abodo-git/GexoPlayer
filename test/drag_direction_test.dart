import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A row that is being dragged keeps the direction the list is laid out in.
///
/// A drag proxy is built in the app's Overlay, and the Overlay sits above the
/// page: its direction is the root's, left to right, whatever the list was
/// reading. So a row dragged in an Arabic list came out mirrored - the handle
/// jumped to the other edge, the edit and remove buttons went with it and the
/// name changed sides - while every row around it stayed put. He photographed
/// exactly that in the playlist editor.
///
/// What is asserted is the direction every row in the tree is laid out in, read
/// off the tree: before the drag, while one row is in the air, and after the
/// drop. A mirrored row is a row whose direction is not the list's, whichever
/// way the list is reading.
void main() {
  setUpAll(loadTestFonts);

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Set<TextDirection> rowDirections(WidgetTester tester) => {
        for (final e in find.byType(ListTile).evaluate())
          Directionality.of(e),
      };

  for (final lang in [GxLang.ar, GxLang.en]) {
    testWidgets('every row is laid out the same way while one is dragged ('
        '${lang.name})', (tester) async {
      GxL10n.lang = lang;
      addTearDown(() => GxL10n.lang = GxLang.en);
      // Desktop is the platform this ships on, and it is the one whose default
      // drag handle is a visible control the test can take hold of.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpPage(tester);

      final expected = lang == GxLang.ar ? TextDirection.rtl : TextDirection.ltr;
      expect(rowDirections(tester), {expected},
          reason: 'the rows are not laid out in the page\'s direction before '
              'anything is dragged');

      final handles = find.byIcon(Icons.drag_handle);
      expect(handles.evaluate().length, greaterThan(2),
          reason: 'the desktop drag handles are not drawn');
      // A lifted row is a row drawn in the app's Overlay. That is the whole
      // difference between the proxy and the row it came from, and it is what
      // makes the direction question askable at all.
      bool anyLifted() => find.byType(ListTile).evaluate().any((e) {
            var lifted = false;
            e.visitAncestorElements((a) {
              if (a.widget is Overlay) lifted = true;
              return !lifted;
            });
            return lifted;
          });
      final gesture = await tester.startGesture(tester.getCenter(handles.at(1)));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump(const Duration(milliseconds: 300));
      expect(anyLifted(), isTrue,
          reason: 'nothing was lifted: the drag never started');

      expect(rowDirections(tester), {expected},
          reason: 'a dragged row is laid out the other way round from the rows '
              'around it, in ${lang.name}');

      await gesture.up();
      await tester.pumpAndSettle();
      expect(rowDirections(tester), {expected},
          reason: 'a row laid out the other way round after the drop, in '
              '${lang.name}');
    });
  }
}
