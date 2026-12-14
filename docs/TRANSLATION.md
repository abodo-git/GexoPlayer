# What stays English, and why

The app speaks English and Arabic. A Latin string on screen is therefore a
question, and this file is the answer for every one that was asked. The scan
that produced it: every string literal in `lib/` that is drawn or passed to a
platform call, then judged one at a time. Most hits were `tr(` calls split
across lines; what is left is below.

## The rule

A string that a person reads is translated. A string that is a token - a key
name, a unit, a font family, a physical key - is not. If a translation would
be long enough to change a layout, the label gets shorter or the layout gets
room; a long translation that costs a control its state is worse than an
English word.

## The seven that stay English

1. **`A-B`** - the feature's own name. Its *states* are translated
   («من A», «تكرار A-B»); the name reads the same in both languages.
2. **`monospace`** - a font family. Never drawn.
3. **Units: `dB`, `Hz`, `%`, `x` for speed** - read the same in both.
4. **`GexoPlayer`** - the product name, one word, in the window title and About.
   It matches its siblings (GexoCreator, GexoNet, GexoClip) and the header.
5. **Physical key labels in the shortcuts sheet** - `Ctrl + F`, `Esc`,
   `Media keys`. The sentence beside each one is translated, and
   `test/l10n_catalogue_test.dart` checks that list.
6. **Semantic keys** - `duplicate`, `playlist`, `gexo-queue`. Widget
   semantics and channel names, not text.
7. **`gxUnawaited` site labels** - `PLAY from the queue`, `TRAY menu
   refresh`. Log lines, English on purpose: a log is read by whoever is
   sent it, and one language is easier to search than two.

## One that was not, and was fixed

`dialogTitle: 'Save playlist'` - the OS save dialog's own title, English
whatever the app's language was, in both export routes. The key existed with
Arabic already; it was simply not passed through `tr()`. A guard in
`test/l10n_literal_test.dart` now refuses a bare literal `dialogTitle`.

## A map that looks untranslated and is not

The tag editor's field labels (`Title`, `Artist`, `Track number`) are English
in the source map and are passed through `tr()` where they are drawn, with
Arabic for all six. Named here because the map reads as a defect to anyone who
opens the file.
