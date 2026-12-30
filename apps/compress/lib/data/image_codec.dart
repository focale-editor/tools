import 'dart:math' as math;
import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:focale_compress/data/indexed_png.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/codec.dart';
import 'package:focale_raster/limits.dart';
import 'package:imcodec_native/imcodec_native.dart' as img;

/// Checks actual signatures before giving bytes to any image codec.
StillFormat identify(Uint8List bytes) {
  checkBytes(bytes);
  final img.ImageFormat? format = rasterFormat(bytes);
  if (format == img.NativeImageFormat.avif) {
    // AVIF sequences can carry both the still and the sequence brands.
    final ByteData data = ByteData.sublistView(bytes);
    final int size = data.getUint32(0);
    final int start = size == 1 ? 16 : 8;
    final int end = size == 1
        ? data.getUint32(12)
        : size == 0
        ? bytes.length
        : size;
    for (int i = start; i + 4 <= end; i += 4) {
      if (i != start + 4 && data.getUint32(i) == 0x61766973) throw Problem.animated;
    }
    return StillFormat.avif;
  }
  if (format == img.ImageFormat.jpeg) return StillFormat.jpg;
  if (format != img.ImageFormat.png && format != img.ImageFormat.webp) throw Problem.unsupported;
  final anim.AnimationInfo? info = anim.inspectAnimation(
    bytes,
    options: const anim.AnimationDecodeOptions(maxCanvasPixels: maxPixels, maxEncodedBytes: maxInputBytes),
  );
  if (info != null && info.isAnimated) throw Problem.animated;
  return format == img.ImageFormat.png ? StillFormat.png : StillFormat.webp;
}

/// Flutter Web cannot reliably display AVIF on all engines. Decode the
/// actual AVIF payload in the codec worker and wrap its pixels in a fast PNG.
/// This display copy never participates in size calculations or downloads.
Future<Uint8List> previewBytes(Uint8List bytes) async {
  if (img.NativeImageFormat.sniff(bytes) != img.NativeImageFormat.avif) return bytes;
  final img.Image image = await decodeRaster(bytes, img.NativeImageFormat.avif);
  return encodeStill(image, format: StillFormat.png, pngLevel: 1);
}

/// Decodes once and performs every trial from that original, including resizing.
Future<Result> processImage(
  Uint8List bytes,
  Options options, {
  required void Function() check,
  required Future<PalettePng> Function(img.Image image, int maximum, int? targetBytes) palette,
  required Future<img.Image> Function(img.Image source, int width, int height) resize,
}) async {
  final StillFormat input = identify(bytes);
  final StillFormat format = options.format ?? input;
  final img.ImageFormat type = rasterFormat(bytes)!;
  final img.Image source = await decodeRaster(bytes, type);
  check();
  img.DecodedImageMetadata? info;
  try {
    info = img.inspectImage(bytes);
  } on img.ImageCodecException {
    // A malformed optional packet does not invalidate already decoded pixels.
  }
  final bool transparent = format == StillFormat.jpg && hasTransparency(source);
  img.Image current = source;
  double currentScale = 1;
  return compress(
    bytes: bytes,
    input: input,
    options: options,
    width: source.width,
    height: source.height,
    transparent: transparent,
    highDepth: (info?.bitsPerChannel ?? 8) > 8,
    metadata:
        info != null &&
        (info.iccProfile != null ||
            info.exifMetadata != null ||
            info.iptcMetadata != null ||
            info.xmpMetadata != null ||
            info.extendedXmpMetadata != null),
    encode: (quality, scale) async {
      check();
      if (currentScale != scale) {
        current = await resize(
          source,
          math.max(1, (source.width * scale).round()),
          math.max(1, (source.height * scale).round()),
        );
        currentScale = scale;
        check();
      }
      final int? maximum = options.pngColors;
      final int? target = options.targetKib;
      final PalettePng? indexed = format == StillFormat.png && maximum != null
          ? await palette(current, maximum, target == null ? null : target * 1024)
          : null;
      final Uint8List encoded =
          indexed?.bytes ?? await encodeStill(current, format: format, quality: quality, pngLevel: 9);
      check();
      return (
        bytes: encoded,
        width: current.width,
        height: current.height,
        quality: format == StillFormat.png ? null : quality,
        colors: indexed?.colors,
      );
    },
  );
}
