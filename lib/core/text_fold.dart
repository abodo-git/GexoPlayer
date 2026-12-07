/// How many strings have been folded, for the tests that guard against a
/// fold-per-entry loop. Nothing in the app reads it.
int folds = 0;

/// Folding for search boxes, so a match is about the letters a person types
/// rather than the code points a tag happens to carry.
///
/// Arabic is the reason this exists: a track tagged "أحمد" has to be found by
/// typing "احمد", "أحمد" or "احمد" with a hamza, "فاطمة" by typing "فاطمه",
/// and any of them with or without the short vowels and the tatweel that
/// arrive in real tags. Case folding is the Latin half of the same job.
///
/// Both sides go through it: the query and the text being searched.
/// Matching only. Nothing folded here is ever shown: rows, headers and counts
/// keep the original string, because a search that rewrites what the user
/// reads is a worse bug than one that misses.
String foldForSearch(String s) {
  folds++;
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if (_drop.contains(r) || _space.contains(r)) continue;
    if (r >= 0x0660 && r <= 0x0669) {
      out.writeCharCode(0x30 + (r - 0x0660)); // ٠-٩
      continue;
    }
    if (r >= 0x06F0 && r <= 0x06F9) {
      out.writeCharCode(0x30 + (r - 0x06F0)); // ۰-۹
      continue;
    }
    out.writeCharCode(_fold[r] ?? r);
  }
  return out.toString();
}

/// Whitespace is not a letter either, and Arabic names are written both ways:
/// a query for "عبد الله" has to find a track tagged "عبدالله".
const _space = <int>{
  0x20,
  0x09,
  0x0A,
  0x0D,
  0x00A0,
  0x2000,
  0x2002,
  0x2003,
  0x2009,
  0x200A,
  0x202F,
  0x205F,
  0x3000,
};

/// Letters that are the same letter to a reader looking for a track.
const _fold = <int, int>{
  0x0622: 0x0627, // آ -> ا
  0x0623: 0x0627, // أ -> ا
  0x0625: 0x0627, // إ -> ا
  0x0671: 0x0627, // ٱ -> ا
  0x0629: 0x0647, // ة -> ه
  0x0649: 0x064A, // ى -> ي
  0x06CC: 0x064A, // Persian yeh -> ي
  0x06A9: 0x0643, // Persian kaf -> ك
  0x0624: 0x0648, // ؤ -> و
  0x0626: 0x064A, // ئ -> ي
};

/// Marks that carry no letter: the short vowels and tanwin, shadda, sukun,
/// the superscript alef, and tatweel, which is only a stretched stroke.
const _drop = <int>{
  0x0640, // ـ tatweel
  0x064B, // ً
  0x064C, // ٌ
  0x064D, // ٍ
  0x064E, // َ
  0x064F, // ُ
  0x0650, // ِ
  0x0651, // ّ shadda
  0x0652, // ْ sukun
  0x0653, // ٓ
  0x0654, // ٔ
  0x0655, // ٕ
  0x0656, // ٖ
  0x0657, // ٗ
  0x0658, // ٘
  0x0670, // ٰ superscript alef
  0x200C, // zero-width non-joiner
  0x200D, // zero-width joiner
  0x200E, // left-to-right mark
  0x200F, // right-to-left mark
  0xFEFF, // byte-order mark
};

/// The typed text, folded for a search box.
///
/// The query is the one string a search may fold on the spot: it arrives once
/// per keystroke. Text that is searched *in* has to come folded from the thing
/// that owns it (GxEntry.folded, GxTrack.folded), because folding it at the
/// call site is the same fold-per-entry loop that made every keystroke cost a
/// full library pass. fold_sites_test fails if this reaches lib/ui.
String foldQuery(String s) => foldForSearch(s.trim());

/// Folds each distinct string once, for text that is not an entry: a playlist
/// name, or a path a playlist names that the library no longer has.
class GxFoldCache {
  final Map<String, String> _folded = {};

  /// How many strings this cache folded, so a test can assert that a second
  /// keystroke folds nothing.
  int folds = 0;

  String of(String s) {
    final hit = _folded[s];
    if (hit != null) return hit;
    folds++;
    return _folded[s] = foldForSearch(s);
  }
}
