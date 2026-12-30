import 'dart:typed_data';

import 'package:focale_compress/data/png_palette.dart';
import 'package:focale_raster/limits.dart';
import 'package:zcodec/zcodec.dart';

/// Actual encoded bytes and number of entries written to the PNG color table.
typedef PalettePng = ({Uint8List bytes, int colors});

/// Finds the largest tested palette that meets the target at this resolution.
///
/// Each trial uses the same original histogram. Start at the requested cap,
/// then search the smaller powers of two only when the target requires it.
PalettePng encodePalettePng(Uint8List pixels, int width, int height, int maximum, int? targetBytes) {
  RangeError.checkValueInInterval(maximum, 2, 256, 'maximum');
  if (width <= 0 || height <= 0 || width * height > maxPixels || pixels.length != width * height * 4) {
    throw const FormatException('Invalid RGBA dimensions');
  }
  final PngPalette palette = PngPalette(pixels);
  PalettePng trial(int colors) => _encode(palette.reduce(colors), width, height);

  PalettePng smallest = trial(maximum);
  if (targetBytes == null || smallest.bytes.length <= targetBytes) return smallest;
  PalettePng? best;
  int low = 1;
  int high = (smallest.colors - 1).bitLength - 1;
  while (low <= high) {
    final int bits = (low + high) ~/ 2;
    final PalettePng candidate = trial(1 << bits);
    if (candidate.bytes.length < smallest.bytes.length) smallest = candidate;
    if (candidate.bytes.length <= targetBytes) {
      best = candidate;
      low = bits + 1;
    } else {
      high = bits - 1;
    }
  }
  return best ?? smallest;
}

/// Writes a color-type 3 PNG with the narrowest legal index and optional alpha.
PalettePng _encode(IndexedPixels image, int width, int height) {
  final int count = image.rgba.length ~/ 4;
  final int depth = switch (count) {
    <= 2 => 1,
    <= 4 => 2,
    <= 16 => 4,
    _ => 8,
  };
  final ByteData header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, depth)
    ..setUint8(9, 3);
  final Uint8List rgb = Uint8List(count * 3);
  final Uint8List alpha = Uint8List(count);
  int transparency = 0;
  for (int i = 0; i < count; i++) {
    rgb.setRange(i * 3, i * 3 + 3, image.rgba, i * 4);
    alpha[i] = image.rgba[i * 4 + 3];
    if (alpha[i] != 255) transparency = i + 1;
  }

  final BytesBuilder output = BytesBuilder(copy: false)..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String name, Uint8List data) {
    final List<int> type = name.codeUnits;
    final Crc32Accumulator crc = Crc32Accumulator()
      ..add(type)
      ..add(data);
    output
      ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
      ..add(type)
      ..add(data)
      ..add((ByteData(4)..setUint32(0, crc.value)).buffer.asUint8List());
  }

  chunk('IHDR', header.buffer.asUint8List());
  chunk('PLTE', rgb);
  if (transparency > 0) chunk('tRNS', Uint8List.sublistView(alpha, 0, transparency));
  chunk('IDAT', const ZlibCodec(level: 6).encode(_pack(image.indices, width, height, depth)));
  chunk('IEND', Uint8List(0));
  return (bytes: output.takeBytes(), colors: count);
}

/// Starts every scanline with filter zero and pads the low bits independently.
Uint8List _pack(Uint8List indices, int width, int height, int depth) {
  final int stride = 1 + (width * depth + 7) ~/ 8;
  final Uint8List rows = Uint8List(height * stride);
  for (int y = 0; y < height; y++) {
    final int offset = y * stride + 1;
    if (depth == 8) {
      rows.setRange(offset, offset + width, indices, y * width);
    } else {
      for (int x = 0; x < width; x++) {
        final int bit = x * depth;
        rows[offset + (bit >> 3)] |= indices[y * width + x] << (8 - depth - (bit & 7));
      }
    }
  }
  return rows;
}
