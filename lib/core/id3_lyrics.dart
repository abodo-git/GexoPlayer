import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_log.dart';

/// The USLT (unsynchronised lyrics) frame from an mp3's ID3v2 tag.
///
/// The tag reader this project uses reads lyrics from APE, Vorbis and MP4 tags
/// and has no USLT path in its mp3 parser, so an mp3 whose lyrics are embedded
/// showed none - and mp3 is most of a Windows library. This reads the one frame
/// and nothing else: no library, no general ID3 parser, no tag writing.
///
/// What it handles: ID3v2.2 (three-letter frame ids), 2.3 and 2.4, with the
/// frame size read as synchsafe only for 2.4 where the spec says so; the
/// encoding byte, the three language bytes, and a description that ends in a
/// terminator whose width depends on the encoding, before the text itself in
/// latin-1, UTF-16 (with or without a byte order mark) or UTF-8.
///
/// What it refuses, by returning null rather than guessing: a tag with the
/// unsynchronisation flag set, whose bytes would have to be un-escaped first,
/// and an extended header. Both are rare in files a person rips today, and a
/// wrong reading of either would be lyrics made of noise.
String? usltFromId3v2(Uint8List bytes) {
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
    if (id == 'USLT' || id == 'ULT') {
      return _usltBody(bytes.sublist(at + headLen, at + headLen + size));
    }
    at += headLen + size;
  }
  return null;
}

/// The USLT frame from an mp3 file's tag, or null when it has none.
///
/// Only the tag is read, not the audio: the header says how long the tag is, so
/// this reads ten bytes and then exactly that many.
Future<String?> usltFromFile(File file) async {
  RandomAccessFile? raf;
  try {
    raf = await file.open();
    final head = await raf.read(10);
    if (head.length < 10) return null;
    final tagSize = _synchsafe(Uint8List.fromList(head), 6);
    if (tagSize <= 0) return null;
    await raf.setPosition(0);
    final whole = await raf.read(10 + tagSize);
    return usltFromId3v2(Uint8List.fromList(whole));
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

int _synchsafe(Uint8List b, int at) {
  if (at + 4 > b.length) return 0;
  return (b[at] & 0x7F) << 21 |
      (b[at + 1] & 0x7F) << 14 |
      (b[at + 2] & 0x7F) << 7 |
      (b[at + 3] & 0x7F);
}

String? _usltBody(Uint8List body) {
  if (body.length < 5) return null;
  final encoding = body[0];
  // body[1..3] is the language, which this does not use: the app shows lyrics
  // in the track's own script and has no per-language layout.
  var at = 4;
  // The description ends at a terminator whose width follows the encoding.
  if (encoding == 1 || encoding == 2) {
    while (at + 1 < body.length) {
      if (body[at] == 0 && body[at + 1] == 0) {
        at += 2;
        break;
      }
      at += 2;
    }
  } else {
    while (at < body.length && body[at] != 0) {
      at++;
    }
    at++;
  }
  if (at >= body.length) return null;
  final text = _decode(body.sublist(at), encoding);
  final trimmed = text.replaceAll('\u0000', '').trim();
  return trimmed.isEmpty ? null : trimmed;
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
      little ? (bytes[i] | (bytes[i + 1] << 8)) : ((bytes[i] << 8) | bytes[i + 1]),
    );
  }
  return String.fromCharCodes(units);
}
