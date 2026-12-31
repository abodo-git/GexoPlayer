import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';

import 'support/log_cleanup.dart';

/// The tray menu's rows and its version line, held down where they can be.
///
/// He photographed his own menu on 31 December: in Arabic each row's glyph was
/// drawn on top of the word instead of beside it, and on the rows whose letters
/// were thickest the glyph vanished into them entirely. The cause was in the
/// runner's drawing code - the label's right inset was computed as if the glyph
/// column were not there, so the word was right-aligned underneath its own
/// glyph - and the menu's width carried 24 scaled pixels nobody could account
/// for.
///
/// A Win32 menu cannot be photographed from a Linux runner, so the geometry is
/// a header with no Windows in it (windows/runner/tray_layout.h), and the
/// version line is a header with no Windows in it either
/// (windows/runner/app_version.h).
/// Both are compiled and run here, on every machine that runs this suite, the
/// way the start-hidden parse is. What is left unproven is what only his screen
/// can say: that Segoe UI and Segoe MDL2 draw it that way.
void main() {
  test('the runner lays a row out from the shared geometry', () {
    final menu = File('windows/runner/tray_menu.cpp').readAsStringSync();

    expect(menu.contains('GxTrayLabelRect('), isTrue,
        reason: 'the label rect is not taken from tray_layout.h, so the two '
            'reading directions are two pieces of arithmetic again');
    expect(menu.contains('GxTrayGlyphRect('), isTrue,
        reason: 'the glyph rect is not taken from tray_layout.h');
    expect(menu.contains('GxTrayMenuWidth('), isTrue,
        reason: 'the width is not the one tray_layout.h computes, so the glyph '
            'column can be left out of it');
    expect(menu.contains('text_rect.right -= padding_;'), isFalse,
        reason: 'the label is inset by the padding alone again: in a '
            'right-to-left menu that puts the word underneath its glyph');
    expect(menu.contains('DrawTextW(dc, row.label.c_str(), -1, &extent,'),
        isTrue,
        reason: 'the labels are not measured with DrawText, so the width and '
            'the drawing are two different layout engines');
  });

  test('the version line comes from the build, not from a string', () {
    final header = File('windows/runner/app_version.h').readAsStringSync();
    final menu = File('windows/runner/tray_menu.cpp').readAsStringSync();

    expect(header.contains('FLUTTER_VERSION'), isTrue,
        reason: 'app_version.h does not read the definition the build fills '
            'from pubspec.yaml');
    final literal = RegExp(r'\d+\.\d+\.\d+');
    expect(literal.hasMatch(header), isFalse,
        reason: 'a version number is written into app_version.h, which makes '
            'it a second place to forget when pubspec.yaml moves');
    expect(menu.contains('GxAppNameAndVersionW()'), isTrue,
        reason: 'the menu does not draw the app name and version at all');
  });

  test('the version line is drawn in the app\'s quiet tone', () {
    final dart = File('lib/core/tray_windows.dart').readAsStringSync();
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final look = File('lib/core/tray.dart').readAsStringSync();
    final page = File('lib/ui/player_page.dart').readAsStringSync();

    // The same rule the channel's other fields are held to: a field one end
    // sends and the other does not read is silent.
    expect(look.contains('final int quiet;'), isTrue,
        reason: 'the look has no quiet tone for the footer');
    expect(dart.contains("'quiet': look.quiet"), isTrue,
        reason: 'the Dart end never sends the quiet tone');
    expect(runner.contains('read_colour("quiet"'), isTrue,
        reason: 'the runner never reads the quiet tone, so the footer falls '
            'back to a colour the app does not use');
    expect(page.contains('quiet: p.quietText.toARGB32()'), isTrue,
        reason: 'the quiet tone is not the palette\'s own quiet text');
  });

  test('the geometry and the version answer correctly, compiled and run here',
      () {
    // The two pieces of the runner that do not need Windows, so they are
    // checked
    // on every machine that runs this suite instead of only on his.
    final probe = Process.runSync(
      'sh',
      ['-c', 'command -v g++ || command -v clang++'],
    );
    final compiler = (probe.stdout as String).trim();
    expect(compiler, isNotEmpty,
        reason: 'no C++ compiler here, so the tray menu geometry is unproven '
            'this machine - install one rather than skipping this');

    final dir = Directory.systemTemp.createTempSync('gx_tray_layout');
    addTearDown(() => deleteTestDir(dir));

    // Compiled twice: once as a build that carries a version, the way the
    // Windows build carries pubspec.yaml's, and once as a build that does not.
    // A number that came from a literal in the source would answer the same in
    // both.
    void buildAndRun({required String define, required String wanted}) {
      final exe = p.join(
        dir.path,
        define.isEmpty ? 'tray_layout_test' : 'tray_layout_test_v',
      );
      // The definition goes into the command text rather than in as an
      // argument: the shell is what turns \" into the quote the compiler
      // wants, and an argument arrives with the backslashes still on.
      final compile = Process.runSync('sh', [
        '-c',
        r'"$0" -std=c++17 -I windows/runner ' +
            define +
            r' tool/win/tray_layout_test.cpp -o "$1"',
        compiler,
        exe,
      ]);
      expect(compile.exitCode, 0,
          reason: 'the layout test did not compile:\n${compile.stderr}');

      final run = Process.runSync('sh', ['-c', r'"$0"', exe]);
      expect(run.exitCode, 0,
          reason: 'the layout answered wrongly:\n${run.stdout}');
      expect(run.stdout as String, contains('all tray menu layout answers'),
          reason: 'the test ran but did not report its answers');
      expect(run.stdout as String, contains('version line: $wanted'),
          reason: 'the version line is not the one the build was given');
    }

    buildAndRun(
      define: r'-DFLUTTER_VERSION=\"9.9.9\"',
      wanted: 'GexoPlayer 9.9.9',
    );
    buildAndRun(define: '', wanted: 'GexoPlayer');
  });
}
