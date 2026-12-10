import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_log.dart';

/// Lyrics that live inside an mp3's ID3v2 tag.
///
/// The tag reader this project uses reads lyrics from APE, Vorbis and MP4 tags
/// and has no lyrics path in its mp3 parser, so an mp3 whose lyrics are
/// embedded showed none - and mp3 is most of a Windows library. This reads the
/// frames that carry lyrics and nothing else: no library, no general ID3
/// parser, no tag writing.
///
/// Two frames carry them, and both are read here because both are in files
/// people own. USLT is the standard one. The other is a TXXX frame whose
/// description is the string "USLT" or "LYRICS" - which is what ffmpeg writes
/// for `-metadata lyrics`: a frame id of TXXX, a description of "USLT" and the
/// text in the value. An earlier reading of that file with `strings` showed
/// "USLT" and was taken for a USLT frame; parsing the frame walk showed a
/// 60-byte tag holding TXXX and TSSE and no USLT at all. A reader that only
/// knows the standard frame cannot read the files ffmpeg makes.
///
/// What it handles: ID3v2.2 (three-letter frame ids), 2.3 and 2.4, with the
/// frame size read as synchsafe only for 2.4 where the spec says so; the
/// encoding byte, three language bytes on USLT only, a description that ends in
/// a terminator whose width depends on the encoding, then the text itself in
/// latin-1, UTF-16 (with or without a byte order mark) or UTF-8. A real USLT
/// frame wins over a TXXX one, because the standard frame is the one a person
/// asked for when they wrote it.
///
/// What it refuses, by returning null rather than guessing: a tag with the
/// unsynchronisation flag set, whose bytes would have to be un-escaped first,
/// and an extended header. Both are rare in files a person rips today, and a
/// wrong reading of either would be lyrics made of noise.
String? embeddedLyricsFromId3v2(Uint8List bytes) {
  if (bytes.length < 10) return null;
  if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) return null; // ID3
  final major = bytes[3];
  if (major < 2 || major > 4) return null;
  final flags = bytes[5];
  if (flags & 0x80 != 0) return null; // unsynchronisation
  if (flags & 0x40 != 0) return null; // extended header
  final tagSize = _synchsafe(bytes, 6);
  if (tagSize <= 0) return null;
  final end = (10 + tagSize).clamp(0, bytes.length);

  final idLen = major == 2 ? 3 : 4;
  final headLen = major == 2 ? 6 : 10;
  String? fromTxxx;
  var at = 10;
  while (at + headLen <= end) {
    final id = String.fromCharCodes(bytes.sublist(at, at + idLen));
    if (!id.codeUnits.any((c) => c != 0)) break; // padding
    final size = major == 2
        ? (bytes[at + 3] << 16) | (bytes[at + 4] << 8) | bytes[at + 5]
        : (major == 4
              ? _synchsafe(bytes, at + 4)
              : (bytes[at + 4] << 24) |
                    (bytes[at + 5] << 16) |
                    (bytes[at + 6] << 8) |
                    bytes[at + 7]);
    if (size <= 0 || at + headLen + size > end) break;
    final body = bytes.sublist(at + headLen, at + headLen + size);
    if (id == 'USLT' || id == 'ULT') {
      // The standard frame: three language bytes sit between the encoding and
      // the description, and they are not used here because the app shows
      // lyrics in the track's own script.
      final text = _afterDescription(body, skip: 3);
      if (text != null) return text;
    } else if (id == 'TXXX' || id == 'TXX') {
      fromTxxx ??= _txxxLyrics(body);
    }
    at += headLen + size;
  }
  return fromTxxx;
}

/// The lyrics in an mp3's tag, or null when it has none.
///
/// Only the tag is read, not the audio: the header says how long the tag is, so
/// this reads ten bytes and then exactly that many.
Future<String?> embeddedLyricsFromFile(File file) async {
  RandomAccessFile? raf;
  try {
    raf = await file.open();
    final head = await raf.read(10);
    if (head.length < 10) return null;
    final tagSize = _synchsafe(Uint8List.fromList(head), 6);
    if (tagSize <= 0) return null;
    await raf.setPosition(0);
    final whole = await raf.read(10 + tagSize);
    return embeddedLyricsFromId3v2(Uint8List.fromList(whole));
  } catch (e) {
    // A file with no tag at all returns null without throwing; reaching here
    // means the open or the read failed, and "unreadable" must not look the
    // same as "no lyrics" in the only place a person can look afterwards.
    unawaited(GxAppLog.write(
        'LYRICS ${file.path} has a tag that could not be read, no lyrics '
        'shown: $e'));
    return null;
  } finally {
    await raf?.close();
  }
}

/// A TXXX frame's value, when its description says it holds lyrics.
///
/// The description is the whole discriminator: TXXX is the frame for anything a
/// tagger wants to add, so the value of one called REPLAYGAIN_TRACK_GAIN is a
/// number, not lyrics, and is left alone.
String? _txxxLyrics(Uint8List body) {
  if (body.isEmpty) return null;
  final encoding = body[0];
  final desc = _readDescription(body, 1, encoding);
  if (desc == null) return null;
  final name = desc.text.toUpperCase();
  if (name != 'USLT' && name != 'LYRICS') return null;
  return _decodeText(body.sublist(desc.next), encoding);
}

/// The text after a frame's description, for a frame that has no language
/// bytes of its own (USLT passes skip: 3 to step over them).
String? _afterDescription(Uint8List body, {required int skip}) {
  if (body.length < skip + 1) return null;
  final encoding = body[0];
  final desc = _readDescription(body, 1 + skip, encoding);
  if (desc == null) return null;
  return _decodeText(body.sublist(desc.next), encoding);
}

/// A description that ends at a terminator whose width follows the encoding,
/// with where the rest of the frame starts.
({String text, int next})? _readDescription(
    Uint8List body, int start, int encoding) {
  var at = start;
  if (encoding == 1 || encoding == 2) {
    while (at + 1 < body.length) {
      if (body[at] == 0 && body[at + 1] == 0) {
        // _decode, not _utf16: a UTF-16 description can open with a byte order
        // mark, and a description compared with the mark still on it is never
        // equal to "LYRICS".
        final text = _decode(body.sublist(start, at), encoding);
        return (text: text, next: at + 2);
      }
      at += 2;
    }
    return null;
  }
  while (at < body.length && body[at] != 0) {
    at++;
  }
  if (at >= body.length) return null;
  final text = latin1.decode(body.sublist(start, at), allowInvalid: true);
  return (text: text, next: at + 1);
}

String? _decodeText(List<int> bytes, int encoding) {
  final text = _decode(bytes, encoding).replaceAll('\u0000', '').trim();
  return text.isEmpty ? null : text;
}

int _synchsafe(Uint8List b, int at) {
  if (at + 4 > b.length) return 0;
  return (b[at] & 0x7F) << 21 |
      (b[at + 1] & 0x7F) << 14 |
      (b[at + 2] & 0x7F) << 7 |
      (b[at + 3] & 0x7F);
}

String _decode(List<int> bytes, int encoding) {
  switch (encoding) {
    case 0:
      return latin1.decode(bytes, allowInvalid: true);
    case 3:
      return utf8.decode(bytes, allowMalformed: true);
    case 1:
      if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _utf16(bytes.sublist(2), little: true);
      }
      if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _utf16(bytes.sublist(2), little: false);
      }
      // No byte order mark: the spec says it should be there, and files in the
      // wild are little-endian far more often than not.
      return _utf16(bytes, little: true);
    case 2:
      return _utf16(bytes, little: false);
    default:
      return latin1.decode(bytes, allowInvalid: true);
  }
}

String _utf16(List<int> bytes, {required bool little}) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(
      little
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]),
    );
  }
  return String.fromCharCodes(units);
}
