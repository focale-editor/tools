import 'dart:math';
import 'dart:typed_data';

import 'package:focale_compress/data/indexed_png.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:test/test.dart';

/// Creates a noisy RGBA canvas that cannot fit a PNG color table exactly.
Uint8List _texture(int width, int height) {
  final Random random = Random(53);
  final Uint8List pixels = Uint8List(width * height * 4);
  for (int i = 0; i < pixels.length; i += 4) {
    pixels[i] = random.nextInt(256);
    pixels[i + 1] = random.nextInt(256);
    pixels[i + 2] = random.nextInt(256);
    pixels[i + 3] = 255;
  }
  return pixels;
}

void main() {
  for (final (int count, int depth) in [(1, 1), (2, 1), (3, 2), (4, 2), (5, 4), (16, 4), (17, 8), (256, 8)]) {
    test('preserves $count RGBA entries with $depth-bit indices on odd scanlines', () {
      const int width = 17, height = 17;
      final Uint8List pixels = Uint8List(width * height * 4);
      for (int i = 0; i < width * height; i++) {
        final int value = i % count;
        pixels.setAll(i * 4, [255 - value, value, 26, value < 2 ? 0 : value]);
      }
      final PalettePng png = encodePalettePng(pixels, width, height, 256, null);
      expect(png.colors, count);
      expect(png.bytes.sublist(24, 26), [depth, 3]);
      expect(ByteData.sublistView(png.bytes).getUint32(33), 3 * count);
      expect(img.decodePng(png.bytes).bytes, pixels);
    });
  }

  test('opaque graphics omit tRNS and use a frequency-weighted palette', () {
    final Uint8List pixels = Uint8List.fromList([
      for (int i = 0; i < 99; i++) ...[255, 0, 0, 255],
      235,
      0,
      0,
      255,
      0,
      0,
      255,
      255,
    ]);
    final PalettePng png = encodePalettePng(pixels, 101, 1, 2, null);
    expect(String.fromCharCodes(png.bytes, 55, 59), 'IDAT');
    final img.Image decoded = img.decodePng(png.bytes);
    expect(decoded.bytes.sublist(0, 4), [255, 0, 0, 255]);
    expect(decoded.bytes.sublist(400), [0, 0, 255, 255]);
  });

  test('soft edges retain their hue and endpoints when reduced', () {
    final Uint8List pixels = Uint8List.fromList([
      for (int alpha = 0; alpha < 256; alpha++) ...[alpha == 0 ? 255 : 19, 80, 204, alpha],
    ]);
    final PalettePng png = encodePalettePng(pixels, 256, 1, 16, null);
    final Uint8List decoded = img.decodePng(png.bytes).bytes;
    expect(decoded[3], 0);
    expect(decoded.last, 255);
    for (int i = 0; i < decoded.length; i += 4) {
      expect(decoded[i + 3], closeTo(i ~/ 4, 16));
      if (decoded[i + 3] != 0) expect(decoded.sublist(i, i + 3), [19, 80, 204]);
    }
  });

  test('coarsening the histogram keeps alpha endpoints and limits visual error', () {
    final Uint8List pixels = _texture(303, 257);
    for (int i = 0; i < pixels.length; i += 4) {
      pixels[i + 3] = const [255, 254, 0, 127, 1][(i ~/ 4) % 5];
    }
    final PalettePng png = encodePalettePng(pixels, 303, 257, 256, null);
    final Uint8List decoded = img.decodePng(png.bytes).bytes;
    expect(png.colors, lessThanOrEqualTo(256));
    double error = 0;
    for (int i = 0; i < decoded.length; i += 4) {
      final int alpha = pixels[i + 3];
      final int actual = decoded[i + 3];
      if ((alpha == 0 || alpha == 255) && actual != alpha) fail('Alpha changed at byte $i');
      for (int c = i; c < i + 3; c++) {
        error += (pixels[c] * alpha - decoded[c] * actual).abs() / 255;
      }
    }
    expect(error / (decoded.length ~/ 4 * 3), lessThan(14));
  });

  test('target search reuses original pixels and returns measured PNG bytes', () {
    final Uint8List pixels = _texture(127, 69);
    final Uint8List before = pixels.sublist(0);
    PalettePng encode(int maximum, [int? target]) => encodePalettePng(pixels, 127, 69, maximum, target);
    final PalettePng sixteen = encode(16);
    final PalettePng result = encode(256, sixteen.bytes.length);
    expect(result.colors, 16);
    expect(result.bytes, sixteen.bytes);
    expect(encode(256, 1).bytes, encode(2).bytes);
    expect(encode(4, 100000).colors, 4);
    expect(pixels, before);
  });

  test('invalid palette sizes and malformed canvases are rejected before allocation', () {
    for (final maximum in [0, 1, 257]) {
      expect(() => encodePalettePng(Uint8List(4), 1, 1, maximum, null), throwsRangeError);
    }
    for (final (int width, int height) in [(0, 1), (-1, 2), (3, 2), (5000, 5000)]) {
      expect(() => encodePalettePng(Uint8List(4), width, height, 16, null), throwsFormatException);
    }
  });
}
