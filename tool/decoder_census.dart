/// Every call in the engine that acts on a decoder, and what it says about the
/// other side.
///
/// Six defects were found in the crossfade one at a time, and four of them had
/// one shape: something set on the single decoder that existed when it was
/// written, never taught about the second one. Volume, pause, speed, the filter
/// chain. Finding them one per evening is not a method, so the method is a
/// census: every call that reaches a decoder is either on a named side - it
/// says which side it means - or on the audible side, and then the line carries
/// a reason why the other side is not involved.
///
/// The reason is the interesting half. A call on the audible side with no
/// reason is not necessarily wrong, but nobody has said why it is right, and
/// that is the state every one of those four defects was in.
///
/// Pure Dart over the file's text, so its test drives it in process.
library;

/// The reason marker, on the call's line or the two above it.
const oneSideMarker = '// one side:';

/// A decoder receiver: the audible side by name, or a side named explicitly.
final _call = RegExp(
  r'\b(audible|_audible|_spare|spare|old|into|backend|side)\.([a-zA-Z_][a-zA-Z0-9_]*)',
);

/// One call that reaches a decoder.
typedef DecoderSite = ({
  int line,
  String receiver,
  String call,
  bool namedSide,
  bool hasReason,
});

/// The decoder call sites in [source], in file order.
///
/// A comment line is skipped: the doc comments in this engine name calls on
/// purpose, and a census that counted its own documentation would drown.
List<DecoderSite> decoderSites(String source) {
  final lines = source.split('\n');
  final out = <DecoderSite>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('//')) continue;
    for (final m in _call.allMatches(line)) {
      final receiver = m.group(1)!;
      final named = receiver != 'audible' && receiver != '_audible';
      final near = <String>[
        line,
        if (i > 0) lines[i - 1],
        if (i > 1) lines[i - 2],
      ].any((l) => l.contains(oneSideMarker));
      out.add((
        line: i + 1,
        receiver: receiver,
        call: m.group(2)!,
        namedSide: named,
        hasReason: near,
      ));
    }
  }
  return out;
}

/// The census line for [source], and whether every audible-side call carries a
/// reason.
///
/// The counts are in the line because a number printed every cycle cannot go
/// quiet without being seen - the same argument the gate's own test count makes.
({String line, bool ok, List<int> missing}) decoderCensus(String source) {
  final sites = decoderSites(source);
  if (sites.isEmpty) {
    return (
      line: 'decoder census: no call sites found - a census of nothing is not a '
          'pass',
      ok: false,
      missing: const [],
    );
  }
  final named = sites.where((s) => s.namedSide).length;
  final audible = sites.where((s) => !s.namedSide).toList();
  final missing = audible.where((s) => !s.hasReason).map((s) => s.line).toList();
  final ok = missing.isEmpty;
  return (
    line: 'decoder census: ${sites.length} sites, $named on a named side, '
        '${audible.length} on the audible side (${audible.length - missing.length} '
        'with a reason, ${missing.length} without), ${ok ? 'pass' : 'FAIL'}',
    ok: ok,
    missing: missing,
  );
}
