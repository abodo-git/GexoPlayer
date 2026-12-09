import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/support.dart';

/// The banner he sees when the saved queue could not be read: the real
/// PlayerPage, in Arabic, at the widths a phone actually uses. A new piece of
/// chrome nobody has looked at is the one that overflows in RTL.
///
/// Two states, because they say different things: a restore that threw (no
/// file to name) and a file that existed but could not be read (the banner has
/// to name the file it kept, and that line is the long one at 200).
class _Broken extends StateStore {
  _Broken(File f) : super(file: f);
  @override
  Future<GxPlayerState> load() async =>
      throw const FileSystemException('the saved queue cannot be read');
}

/// A queue that loads fine: the baseline the banner is compared against.
class _Healthy extends StateStore {
  _Healthy(File f) : super(file: f);
  @override
  Future<GxPlayerState> load() async =>
      GxPlayerState()
        ..positionMs = 4242
        // The page takes its language from the saved state, so the fixture has
        // to say Arabic or these frames are not the RTL ones they claim to be.
        ..lang = GxLang.ar;
}

class _Unreadable extends StateStore {
  _Unreadable(File f) : live = f, super(file: f);
  final File live;
  @override
  Future<GxPlayerState> load() async {
    loadError = 'FormatException: unexpected end of input';
    asidePath = '${live.path}.corrupt-1796558510591862';
    return GxPlayerState()..lang = GxLang.ar;
  }
}

/// The smallest type actually painted on the frame: font size times any scale
/// the render tree applies to it (a FittedBox can shrink a title to nothing
/// while its style still says 20px).
double? minTypeSize(WidgetTester tester) {
  double? min;
  void visit(RenderObject ro) {
    if (ro is RenderParagraph) {
      final fs = ro.text.style?.fontSize;
      if (fs != null) {
        final m = ro.getTransformTo(null).storage;
        final scale = math.sqrt(m[0] * m[0] + m[1] * m[1]);
        final painted = fs * scale;
        if (min == null || painted < min!) min = painted;
      }
    }
    ro.visitChildren(visit);
  }

  // Every view the binding manages, not "the" view: the accessor that assumed
  // one is the deprecated one, and a second view would otherwise go unmeasured.
  for (final view in tester.binding.renderViews) {
    visit(view);
  }
  return min;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<String?> shot(
    WidgetTester tester,
    double w,
    StateStore store, {
    required String name,
    required bool asideLine,
    bool strict = true,
  }) async {
    GxL10n.lang = GxLang.ar;
    stubPathProvider();
    final tmp = Directory.systemTemp.createTempSync('gxbanner');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final libFile = File('${tmp.path}/library.json');
    final lib = GxLibrary()..favorites.add('/demo/blue_hour.mp3');
    libFile.writeAsStringSync('${lib.toJson()}');

    tester.view.physicalSize = Size(w, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    // Unmount whatever the previous shot left, so this one really builds from
    // scratch (two shots in one test otherwise share a half-torn-down tree).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          // A fresh Navigator per shot: MaterialApp keeps the initial route
          // it was built with, so pumping a second `home` without this would
          // leave the first page (and its store) on screen.
          key: ValueKey('app-$name'),
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: true,
            libraryStore: GxLibraryStore(() async => libFile),
            stateStore: store,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 200 is a stress width below any phone: there the question is whether the
    // banner adds an overflow the page did not already have, so the caller
    // compares the two states instead of demanding each one be clean.
    final overflow = tester.takeException();
    if (strict) {
      expect(overflow, isNull, reason: 'nothing overflowed');
    } else {
      debugPrint('OVERFLOW $name w=${w.toInt()} -> ${overflow ?? 'none'}');
    }
    // A frame that can render the wrong locale and still pass is measuring a
    // page that is not the one shipping.
    expect(GxL10n.rtl, isTrue, reason: 'the frame must be Arabic');
    // The queue header is on every state of the page; the banner's own labels
    // only when there is a banner.
    expect(find.textContaining('قائمة'), findsWidgets,
        reason: 'Arabic copy on screen');
    final type = minTypeSize(tester);
    debugPrint('FRAME type $name w=${w.toInt()} min=$type');
    if (strict) {
      // 200 px is below any phone; there the app bar title collapses to about
      // six pixels (measured), which is recorded rather than asserted.
      expect(type, greaterThanOrEqualTo(9.0),
          reason: 'no text is painted smaller than 9px');
    }
    final hasBanner =
        find.byKey(const ValueKey('load-banner')).evaluate().isNotEmpty;
    if (!hasBanner) {
      // The healthy baseline has no banner to measure: the frame's job there
      // is only the overflow it reports.
      if (Platform.environment['SHOTS_DIR'] != null) {
        await savePng(
          tester,
          key,
          '${Platform.environment['SHOTS_DIR']}/$name.png',
        );
      }
      return overflow?.toString();
    }
    final banner = tester.getRect(find.byKey(const ValueKey('load-banner')));
    final retry = tester.getRect(find.byKey(const ValueKey('load-retry')));
    final fresh = tester.getRect(find.byKey(const ValueKey('load-start-fresh')));
    final screen = tester.getRect(find.byType(PlayerPage));
    final named =
        find.byKey(const ValueKey('load-copy-aside')).evaluate().length;
    debugPrint(
      'FRAME banner $name w=${w.toInt()} banner=$banner retry=$retry '
      'fresh=$fresh screen=$screen '
      'inBounds=${retry.left >= 0 && fresh.right <= screen.right} '
      'asideLine=$named',
    );
    expect(banner.height, lessThan(screen.height * 0.35),
        reason: 'the banner leaves the queue usable');
    expect(retry.left, greaterThanOrEqualTo(screen.left));
    expect(fresh.right, lessThanOrEqualTo(screen.right));
    if (asideLine) {
      expect(named, 1, reason: 'the kept file is named on screen');
    } else {
      expect(named, 0, reason: 'nothing to name when the restore threw');
    }

    if (Platform.environment['SHOTS_DIR'] != null) {
      await savePng(
        tester,
        key,
        '${Platform.environment['SHOTS_DIR']}/$name.png',
      );
    }
    return overflow?.toString();
  }

  for (final w in [320.0, 280.0]) {
    testWidgets('load banner, restore threw, at ${w.toInt()} wide', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('gxstate');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await shot(
        tester,
        w,
        _Broken(File('${tmp.path}/state.json')),
        name: 'load_banner_w${w.toInt()}',
        asideLine: false,
      );
    });

    testWidgets('load banner, kept file named, at ${w.toInt()} wide', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('gxstate');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await shot(
        tester,
        w,
        _Unreadable(File('${tmp.path}/state.json')),
        name: 'load_banner_aside_w${w.toInt()}',
        asideLine: true,
      );
    });
  }

  // 200 is a stress width below any phone. There the question is whether the
  // banner adds an overflow the page did not already have, so the two states
  // are measured in their own tests and compared - one page per test, because
  // a second pump inside one test does not build a second page reliably.
  final overflows = <String, String?>{};

  testWidgets('200 wide, page with a healthy queue', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('gxstate');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    overflows['baseline'] = await shot(
      tester,
      200,
      _Healthy(File('${tmp.path}/state.json')),
      name: 'load_healthy_w200',
      asideLine: false,
      strict: false,
    );
    debugPrint('OVERFLOW 200 baseline=${overflows['baseline']}');
  });

  testWidgets('200 wide, page with the load banner', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('gxstate');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    overflows['banner'] = await shot(
      tester,
      200,
      _Unreadable(File('${tmp.path}/state.json')),
      name: 'load_banner_aside_w200',
      asideLine: true,
      strict: false,
    );
    debugPrint('OVERFLOW 200 banner=${overflows['banner']}');
  });

  test('200 wide: the banner adds no overflow of its own', () {
    double px(String? e) {
      if (e == null) return 0;
      final m = RegExp(r'by ([0-9.]+) pixels').firstMatch(e);
      return m == null ? 1e9 : double.parse(m.group(1)!);
    }

    // A sub-pixel difference is text rounding, not a layout failure: the
    // banner's own copy sits on fractional glyph advances at 200. Anything a
    // person could see is a pixel or more, and that still fails here.
    expect(px(overflows['banner']) - px(overflows['baseline']), lessThan(1.0),
        reason: 'banner ${overflows['banner']} vs baseline '
            '${overflows['baseline']}');
  });
}
