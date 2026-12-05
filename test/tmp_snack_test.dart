import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  testWidgets('snackbar vs gesture bar', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: modernPalette.material(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(
                  content: Text('12 tracks removed'),
                  duration: const Duration(seconds: 6),
                  action: SnackBarAction(label: 'Undo', onPressed: () {}),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final r = tester.getRect(find.byType(SnackBar));
    // ignore: avoid_print
    print('snack=$r bottomGap=${568 - r.bottom}');
    final t = tester.getRect(find.text('12 tracks removed'));
    // ignore: avoid_print
    print('text=$t');
  });
}
