import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/gx_button.dart';

/// The glyph a control draws, whether it draws it directly or through
/// GxDirectionalIcon, which mirrors a directional glyph in a right-to-left
/// layout. A test asking "which control draws this glyph" has to see both, or
/// it goes blind to every control the layout work touched.
IconData? glyphOf(Widget w) => w is Icon
    ? w.icon
    : w is GxDirectionalIcon
    ? w.icon
    : null;

/// Raster density for the screenshot tests. The logical size stays whatever
/// the test asks for; only the PNG gets denser, so Arabic set at 12px can be
/// read at 1:1 instead of guessed at from a 420px-wide frame.
double get shotDpr =>
    double.tryParse(Platform.environment['SHOTS_DPR'] ?? '') ?? 1.0;

/// flutter test renders with a block font by default; load real fonts so
/// screenshots are readable. Fonts are bundled in test/fonts so results match CI.
Future<void> loadTestFonts({bool arabic = false}) async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var any = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        any = true;
      }
    }
    if (any) await loader.load();
  }

  const d = 'test/fonts';
  // Roboto has no Arabic glyphs, so a test that drew Arabic through it drew
  // boxes - and a frames check that cannot read its own screenshot is not a
  // check. The app's theme names NotoSansArabic as a font fallback (see
  // GxTheme._material), so registering the same face here is enough for every
  // test, Arabic or not. DejaVu was the old answer and it was wrong: it covers
  // Hebrew, not Arabic, so every Arabic screenshot this suite produced was
  // boxes. (Test only: the real build takes the font from pubspec.)
  await load('NotoSansArabic', ['assets/fonts/NotoSansArabic.ttf']);
  if (arabic) {
    await load('Roboto', ['$d/DejaVuSans.ttf']);
  } else {
    await load('Roboto', ['$d/Roboto-Regular.ttf', '$d/Roboto-Bold.ttf']);
  }
  await load('MaterialIcons', ['$d/MaterialIcons-Regular.otf']);
  await load('monospace', ['$d/DejaVuSansMono.ttf']);
}

/// Widget tests run without plugins, so desktop persistence (path_provider)
/// throws. Point it at a throwaway temp dir so `persist: true` is testable.
void stubPathProvider() {
  final dir = Directory.systemTemp.createTempSync('gexo-test-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
}

/// Demo library with tags (no files needed).
List<GxTrack> demoTracks({Uint8List? cover}) => [
  GxTrack('/demo/blue_hour.mp3', 'Blue Hour')
    ..artist = 'Gexo Quartet'
    ..album = 'Tone Poems'
    ..duration = const Duration(minutes: 3, seconds: 41)
    ..cover = cover
    ..metaLoaded = true,
  GxTrack('/demo/amber.flac', 'Amber')
    ..artist = 'Alpha Trio'
    ..album = 'Tone Poems'
    ..duration = const Duration(minutes: 4, seconds: 12)
    ..metaLoaded = true,
  GxTrack('/demo/night_drive.mp3', 'Night Drive')
    ..artist = 'Neon Harbor'
    ..album = 'After Dark'
    ..duration = const Duration(minutes: 5, seconds: 3)
    ..metaLoaded = true,
  GxTrack('/demo/untagged.ogg', 'untagged')..metaLoaded = true,
];

/// Render the widget under [key] to a PNG file.
Future<void> savePng(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: shotDpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Pump a widget on a tree that has nothing in it yet.
///
/// Element and focus state survive between tests in the same file: a test that
/// tabs to a control leaves focus on it, and the next test's key presses then
/// go somewhere different from the first test's. Measured, twice: a probe said
/// "arrow keys do nothing" when they worked but the slider was not focused, and
/// the next version said "right works, left does not" when the only difference
/// was which test ran first. Every test that touches focus or keys starts with
/// this, so the correct thing is also the easy thing.
Future<void> pumpFresh(WidgetTester tester, Widget widget) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(widget);
}

/// The owner that holds the live semantics tree.
///
/// The root pipeline owner is not always the one carrying it: measured here,
/// the root's owner existed but the tree hung off the view's. Ask the view
/// first and fall back, rather than assuming either.
SemanticsOwner semanticsOwnerOf(WidgetTester tester) {
  final fromView = tester.binding.renderViews.first.owner?.semanticsOwner;
  final fromRoot = tester.binding.rootPipelineOwner.semanticsOwner;
  final owner = fromView ?? fromRoot;
  // Both nulls are named: a fallback that silently becomes the normal path is
  // how the third silent null in this corner would happen.
  if (owner == null || owner.rootSemanticsNode == null) {
    throw StateError(
      'no semantics tree: view owner=${fromView ?? 'null'}, '
      'root owner=${fromRoot ?? 'null'}. Call tester.ensureSemantics() before '
      'pumping, and pump a frame after it.',
    );
  }
  return owner;
}

/// The semantics node a control actually publishes, found by walking the tree.
///
/// `tester.getSemantics(find.byType(X))` returns the nearest ancestor node, and
/// for a Slider that ancestor is an empty container: no label, no value, no
/// actions. It reads exactly like a control with no accessibility at all.
/// Measured on the seek slider: the finder's node had value "" and 0 actions
/// while the slider's own node carried value "Position 1:00" with increase and
/// decrease. Use this instead, and give it what the node should say.
SemanticsNode semanticsSaying(
  WidgetTester tester,
  bool Function(SemanticsData data) matches, {
  String what = 'a semantics node matching the predicate',
}) {
  final root = semanticsOwnerOf(tester).rootSemanticsNode;
  if (root == null) throw StateError('the semantics tree has no root yet');
  final found = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    if (matches(n.getSemanticsData())) found.add(n);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(root);
  if (found.isEmpty) throw StateError('no semantics node for $what');
  return found.first;
}

/// Wait until [condition] holds, pumping frames between checks.
///
/// A widget test that acts and then asserts is asserting about the app, not
/// about how many frames the machine managed to run. A pump count is a claim
/// that the machine was fast enough; this is a claim that the app got there,
/// with a bound so a real hang fails the test instead of running for ever.
/// Pass [reason] as the thing you are waiting for - it is what the failure
/// message says when it never happens.
Future<void> waitFor(
  WidgetTester tester,
  bool Function() condition, {
  String? reason,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'waited ${timeout.inSeconds}s for ${reason ?? 'the condition'} and it '
        'never held',
      );
    }
    await tester.pump(const Duration(milliseconds: 16));
  }
  // One more frame so anything the last change scheduled has been built.
  await tester.pump();
}

/// Put the keyboard and the focus back to a known state.
///
/// Both are global to the test file, not to the test: a test that presses a
/// modifier and fails before releasing it leaves it pressed for every test
/// after it, and a key message that arrives with no focused node throws inside
/// the framework rather than in the app. Either one turns a single failure
/// into a handful, which is how a flaky suite looks like a broken one.
void resetInputState() {
  HardwareKeyboard.instance.clearState();
  FocusManager.instance.primaryFocus?.unfocus();
}
