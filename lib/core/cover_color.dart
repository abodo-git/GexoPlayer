import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// An accent colour (0xAARRGGBB) picked from RGBA pixels: favours vivid,
/// reasonably bright colours; returns null for grey/black/white art.
int? accentFromPixels(Uint8List rgba, {int step = 1}) {
  const buckets = 24;
  final weight = List<double>.filled(buckets, 0);
  final r = List<double>.filled(buckets, 0);
  final g = List<double>.filled(buckets, 0);
  final b = List<double>.filled(buckets, 0);
  for (var i = 0; i + 3 < rgba.length; i += 4 * step) {
    if (rgba[i + 3] < 128) continue;
    final rr = rgba[i] / 255, gg = rgba[i + 1] / 255, bb = rgba[i + 2] / 255;
    final mx = max(rr, max(gg, bb)), mn = min(rr, min(gg, bb));
    final d = mx - mn;
    if (mx < 0.2 || d < 0.12) continue; // too dark or too grey
    final sat = d / mx;
    double h;
    if (mx == rr) {
      h = ((gg - bb) / d) % 6;
    } else if (mx == gg) {
      h = (bb - rr) / d + 2;
    } else {
      h = (rr - gg) / d + 4;
    }
    final k = ((h * 60 / 360) * buckets).floor() % buckets;
    final w = sat * sat * (0.4 + mx);
    weight[k] += w;
    r[k] += rr * w;
    g[k] += gg * w;
    b[k] += bb * w;
  }
  var best = -1;
  for (var k = 0; k < buckets; k++) {
    if (weight[k] > 0 && (best < 0 || weight[k] > weight[best])) best = k;
  }
  if (best < 0) return null;
  var cr = r[best] / weight[best],
      cg = g[best] / weight[best],
      cb = b[best] / weight[best];
  // Lift very dark accents so they stay readable on a dark UI.
  final lum = 0.2126 * cr + 0.7152 * cg + 0.0722 * cb;
  if (lum < 0.45) {
    final t = (0.45 - lum) / (1 - lum);
    cr += (1 - cr) * t;
    cg += (1 - cg) * t;
    cb += (1 - cb) * t;
  }
  int c(double v) => (v * 255).round().clamp(0, 255);
  return 0xFF000000 | (c(cr) << 16) | (c(cg) << 8) | c(cb);
}

/// Decode [bytes] at thumbnail size and pick an accent colour.
Future<int?> accentFromImage(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 48);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    frame.image.dispose();
    codec.dispose();
    if (data == null) return null;
    return accentFromPixels(data.buffer.asUint8List());
  } catch (_) {
    // error carries nothing: the bytes are not an image the decoder can read,
    // the caller already treats that as "no accent, use the default", and the
    // decoder's message names nothing anyone can act on.
    return null;
  }
}
