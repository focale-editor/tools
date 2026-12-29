import 'dart:math' as math;
import 'dart:typed_data';

import 'package:imcodec_native/imcodec_native.dart' as img;

/// Creates a bounded display copy, keeping the original straight-alpha samples
/// separate from any image passed to a platform preview widget.
Uint8List thumbnail(img.Image image) {
  const int longestSide = 800;
  final double scale = math.min(1, longestSide / math.max(image.width, image.height));
  if (scale == 1) return const img.PngEncoder().encode(image);
  final int width = math.max(1, (image.width * scale).round());
  final int height = math.max(1, (image.height * scale).round());
  final img.Image output = img.Image(width: width, height: height);
  final Uint32List source = Uint32List.sublistView(
    image.bytes.offsetInBytes % 4 == 0 ? image.bytes : Uint8List.fromList(image.bytes),
  );
  final Uint32List target = Uint32List.sublistView(output.bytes);
  for (int y = 0; y < height; y++) {
    final int row = ((y + .5) * image.height / height).floor() * image.width;
    for (int x = 0; x < width; x++) {
      target[y * width + x] = source[row + ((x + .5) * image.width / width).floor()];
    }
  }
  return const img.PngEncoder().encode(output);
}
