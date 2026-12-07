// Does this libmpv actually measure levels?
//
// The engine swap is only worth anything if astats is compiled into the DLL and
// its metadata comes back as a number. This asks mpv directly, through Dart's
// own FFI binding, with no marshaller in the path: the PowerShell harness that
// did this before died with an access violation on the first property call on
// two different runners, and the instrument, not the DLL, was the suspect.
//
// Run on Windows: dart run tool/astats_smoke.dart [dll] [wav]
//
// A build-time probe: its output is the whole point, so printing is the job.
// ignore_for_file: avoid_print
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const int mpvFormatDouble = 5;

typedef _CreateNative = Pointer<Void> Function();
typedef _CreateDart = Pointer<Void> Function();
typedef _InitNative = Int32 Function(Pointer<Void>);
typedef _InitDart = int Function(Pointer<Void>);
typedef _SetOptNative = Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _SetOptDart = int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _CommandNative = Int32 Function(Pointer<Void>, Pointer<Pointer<Utf8>>);
typedef _CommandDart = int Function(Pointer<Void>, Pointer<Pointer<Utf8>>);
typedef _GetPropertyNative = Int32 Function(
    Pointer<Void>, Pointer<Utf8>, Int32, Pointer<Double>);
typedef _GetPropertyDart = int Function(
    Pointer<Void>, Pointer<Utf8>, int, Pointer<Double>);
typedef _WaitEventNative = Pointer<Void> Function(Pointer<Void>, Double);
typedef _WaitEventDart = Pointer<Void> Function(Pointer<Void>, double);
typedef _TerminateNative = Void Function(Pointer<Void>);
typedef _TerminateDart = void Function(Pointer<Void>);

/// A one second 1 kHz tone at half scale, written where mpv can read it.
File writeTone(String path) {
  const rate = 44100;
  const seconds = 2;
  const amplitude = 16000;
  final samples = rate * seconds;
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    final v = (amplitude * math.sin(2 * math.pi * 1000 * i / rate)).round();
    data.setInt16(i * 2, v, Endian.little);
  }
  final header = ByteData(44);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + data.lengthInBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, rate, Endian.little);
  header.setUint32(28, rate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, data.lengthInBytes, Endian.little);
  return File(path)
    ..writeAsBytesSync(
      Uint8List.fromList([
        ...header.buffer.asUint8List(),
        ...data.buffer.asUint8List(),
      ]),
    );
}

void main(List<String> args) {
  // `--plain` skips the filter entirely and only asks whether this dll plays a
  // file at all. It separates "the engine is broken" from "the engine is fine
  // and astats is what dies", which are different problems with different
  // owners.
  final plain = args.contains('--plain');
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final dllPath = positional.isNotEmpty
      ? positional[0]
      : 'build/windows/x64/runner/Release/libmpv-2.dll';
  final dll = File(dllPath);
  if (!dll.existsSync()) {
    stderr.writeln('no dll at $dllPath');
    exit(2);
  }
  final lib = DynamicLibrary.open(dll.absolute.path);
  print('dll under test: ${dll.absolute.path} ${dll.lengthSync()} bytes');

  final tone = writeTone('${Directory.systemTemp.path}\\gexo-tone.wav');
  print('tone: ${tone.path} ${tone.lengthSync()} bytes');

  final create = lib.lookupFunction<_CreateNative, _CreateDart>('mpv_create');
  final init = lib.lookupFunction<_InitNative, _InitDart>('mpv_initialize');
  final setOpt =
      lib.lookupFunction<_SetOptNative, _SetOptDart>('mpv_set_option_string');
  final command = lib.lookupFunction<_CommandNative, _CommandDart>('mpv_command');
  final getProperty =
      lib.lookupFunction<_GetPropertyNative, _GetPropertyDart>('mpv_get_property');
  final waitEvent =
      lib.lookupFunction<_WaitEventNative, _WaitEventDart>('mpv_wait_event');
  final terminate =
      lib.lookupFunction<_TerminateNative, _TerminateDart>('mpv_terminate_destroy');

  final ctx = create();
  if (ctx == nullptr) {
    stderr.writeln('mpv_create returned null');
    exit(1);
  }
  print('mpv_create: ok');

  void option(String name, String value) {
    final rc = setOpt(ctx, name.toNativeUtf8(), value.toNativeUtf8());
    if (rc < 0) {
      // mpv rejects a filter chain it cannot build. On the shipped audio-only
      // engine this is how the missing astats shows up, and it is the same
      // refusal the player gets when the meter switch is turned on: rc -7 is
      // MPV_ERROR_PROPERTY_NOT_FOUND.
      if (name == 'af') {
        stderr.writeln(
            'astats is not available in this dll (af rejected: $rc)');
      } else {
        stderr.writeln('set_option $name=$value failed: $rc');
      }
      exit(1);
    }
  }

  option('vo', 'null');
  option('ao', 'null');
  option('audio-display', 'no');
  if (!plain) option('af', 'astats=metadata=1:reset=1');
  option('terminal', 'no');
  option('msg-level', 'all=error');
  option('config', 'no');

  if (init(ctx) < 0) {
    stderr.writeln('mpv_initialize failed');
    exit(1);
  }
  print('mpv_initialize: ok');

  // mpv_command takes a NULL-terminated array of strings.
  final argv = calloc<Pointer<Utf8>>(3);
  argv[0] = 'loadfile'.toNativeUtf8();
  argv[1] = tone.path.toNativeUtf8();
  argv[2] = nullptr;
  final rc = command(ctx, argv);
  for (var i = 0; i < 2; i++) {
    calloc.free(argv[i]);
  }
  calloc.free(argv);
  if (rc < 0) {
    stderr.writeln('loadfile failed: $rc');
    exit(1);
  }
  print('loadfile: ok');

  if (plain) {
    // Playback only: wait for the position to move, then report it.
    final pos = calloc<Double>();
    var moved = 0.0;
    final stop = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(stop) && moved <= 0) {
      waitEvent(ctx, 0.25);
      if (getProperty(ctx, 'time-pos'.toNativeUtf8(), mpvFormatDouble, pos) >= 0) {
        moved = pos.value;
      }
    }
    calloc.free(pos);
    terminate(ctx);
    if (moved <= 0) {
      stderr.writeln('plain playback never advanced: this dll does not play a file here');
      exit(1);
    }
    print('plain playback ok: time-pos reached ${moved.toStringAsFixed(3)} s');
    exit(0);
  }

  // The key keeps the filter's own prefix: mpv strips "lavfi." and keeps
  // "astats.", so the path is af-metadata/<label>/lavfi.astats.<key>.
  const names = [
    'af-metadata/astats/lavfi.astats.Overall.RMS_level',
    'af-metadata/astats/lavfi.astats.Overall.Peak_level',
  ];
  final found = <String, double>{};
  final buf = calloc<Double>();

  // A core property first, one that needs no filter at all. If the process dies
  // here, the problem is the dll or the way it is driven, not astats; if it
  // survives this and dies on the filter metadata, astats is implicated. Every
  // call is named before it is made so a crash says which one it was.
  print('asking duration (no filter involved)');
  final durationRc =
      getProperty(ctx, 'duration'.toNativeUtf8(), mpvFormatDouble, buf);
  print('duration rc=$durationRc value=${buf.value}');
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  var ticks = 0;
  while (DateTime.now().isBefore(deadline)) {
    waitEvent(ctx, 0.25);
    if (ticks++ == 0) print('wait_event: ok');
    for (final name in names) {
      if (found.containsKey(name)) continue;
      if (ticks == 1) print('asking $name');
      final r = getProperty(ctx, name.toNativeUtf8(), mpvFormatDouble, buf);
      if (r >= 0) {
        found[name] = buf.value;
        print('$name = ${buf.value}');
      }
    }
    if (found.length == names.length) break;
  }
  calloc.free(buf);
  terminate(ctx);

  if (found.isEmpty) {
    stderr.writeln(
        'astats produced no level metadata: the filter is not live in this dll');
    exit(1);
  }
  final rms = found[names[0]];
  if (rms == null) {
    stderr.writeln('RMS_level never came back; peak did: $found');
    exit(1);
  }
  if (rms > -0.1 || rms < -60) {
    stderr.writeln('RMS $rms dBFS is silence or clipping, not a measurement');
    exit(1);
  }
  print('astats measured: RMS ${rms.toStringAsFixed(3)} dBFS');
}
