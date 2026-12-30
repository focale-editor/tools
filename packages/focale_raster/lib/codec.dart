import 'dart:typed_data';

import 'package:focale_raster/limits.dart';
import 'package:imcodec_native/imcodec_native.dart' as img;
// 0.2.12 exposes asynchronous decoders and encoder request builders, but
// only its shared backend can submit those requests to the built-in worker.
// Keep this single integration point pinned until encodeAsync is public.
// ignore: implementation_imports
import 'package:imcodec_native/src/backend/backend.dart' as backend;

/// Still formats supported by the native WebAssembly encoder.
enum StillFormat {
  /// Lossless PNG.
  png,

  /// JPEG on a white matte.
  jpg,

  /// WebP with alpha.
  webp,

  /// AV1 still picture.
  avif,

  /// HEIF with HEVC.
  heic,

  /// JPEG XL.
  jxl,

  /// Tagged Image File Format.
  tiff,

  /// Quite OK Image.
  qoi,
}

/// Detects the still formats handled by the bundled worker without loading it.
img.ImageFormat? rasterFormat(Uint8List bytes) => img.NativeImageFormat.sniff(bytes) ?? img.ImageFormat.sniff(bytes);

/// Opens a supported still image, applying the decoder's display orientation.
///
/// Other formats use a dedicated decoder. Initialize once in the calling isolate.
Future<img.Image> decodeRaster(Uint8List bytes, img.ImageFormat format) async {
  checkBytes(bytes);
  if (format == img.NativeImageFormat.heif) {
    return img.decodeHeifAsync(bytes, options: const img.HeifDecodeOptions(maxPixels: maxPixels));
  }
  if (format == img.NativeImageFormat.avif) {
    return img.decodeAvifAsync(bytes, options: const img.AvifDecodeOptions(maxPixels: maxPixels));
  }
  return switch (format) {
    img.ImageFormat.png => img.decodePngAsync(bytes, options: const img.PngDecodeOptions(maxPixels: maxPixels)),
    img.ImageFormat.jpeg => img.decodeJpegAsync(bytes, options: const img.JpegDecodeOptions(maxPixels: maxPixels)),
    img.ImageFormat.webp => img.decodeWebPAsync(bytes, options: const img.WebPDecodeOptions(maxPixels: maxPixels)),
    img.ImageFormat.jpegXl => img.decodeJpegXlAsync(
      bytes,
      options: const img.JpegXlDecodeOptions(maxPixels: maxPixels),
    ),
    img.ImageFormat.tiff => img.decodeTiffAsync(bytes, options: const img.TiffDecodeOptions(maxPixels: maxPixels)),
    img.ImageFormat.qoi => img.decodeQoiAsync(bytes, options: const img.QoiDecodeOptions(maxPixels: maxPixels)),
    img.ImageFormat.openExr => img.decodeOpenExrAsync(
      bytes,
      options: const img.OpenExrDecodeOptions(maxPixels: maxPixels),
    ),
    _ => throw const FormatException('Unsupported still image'),
  };
}

/// Prepares the bundled codecs on this platform. Call only when needed.
Future<void> initializeCodecs() => img.ImcodecNative.initialize();

/// Composites straight-alpha pixels on white, since the JPEG encoder drops alpha.
img.Image _onWhite(img.Image image) {
  final Uint8List source = image.bytes;
  final Uint8List target = Uint8List(source.length);
  for (int i = 0; i < source.length; i += 4) {
    final int alpha = source[i + 3];
    final int white = (255 - alpha) * 255 + 127;
    target[i] = (source[i] * alpha + white) ~/ 255;
    target[i + 1] = (source[i + 1] * alpha + white) ~/ 255;
    target[i + 2] = (source[i + 2] * alpha + white) ~/ 255;
    target[i + 3] = 255;
  }
  return img.Image.fromRgba(width: image.width, height: image.height, bytes: target, copy: false);
}

/// Encodes one flat picture off the UI thread, without carrying its metadata.
Future<Uint8List> encodeStill(
  img.Image image, {
  required StillFormat format,
  int quality = 85,
  int pngLevel = 6,
  bool lossless = false,
}) async {
  RangeError.checkValueInInterval(quality, 1, 100, 'quality');
  if (image.width * image.height > maxPixels) throw const FormatException('Too many pixels');
  final request = switch (format) {
    .png => const img.NativePngEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.PngEncodeOptions(level: pngLevel)),
    .jpg => const img.NativeJpegEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(_onWhite(image), img.JpegEncodeOptions(quality: quality)),
    .webp => const img.NativeWebPEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.WebPEncodeOptions(quality: lossless ? null : quality)),
    .avif => const img.AvifEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.AvifEncodeOptions(quality: quality, lossless: lossless)),
    .heic => const img.HeifEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.HeifEncodeOptions(quality: quality)),
    .jxl => const img.NativeJpegXlEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, const img.JpegXlEncodeOptions()),
    .tiff => const img.NativeTiffEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, const img.TiffEncodeOptions()),
    .qoi => const img.NativeQoiEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, const img.QoiEncodeOptions()),
  };
  return (await backend.executeAsync(request)).bytes;
}

/// Checks actual samples instead of assuming that an alpha channel is used.
bool hasTransparency(img.Image image) {
  final Uint8List pixels = image.bytes;
  for (int i = 3; i < pixels.length; i += 4) {
    if (pixels[i] < 255) return true;
  }
  return false;
}
