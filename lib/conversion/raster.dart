import 'dart:typed_data';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:imcodec_native/imcodec_native.dart' as img;
// 0.2.12 exposes asynchronous decoders and encoder request builders, but
// only its shared backend can submit those requests to the built-in worker.
// Keep this single integration point pinned until encodeAsync is public.
// ignore: implementation_imports
import 'package:imcodec_native/src/backend/backend.dart' as backend;

/// Detects the still formats handled by the bundled worker without loading it.
img.ImageFormat? rasterFormat(Uint8List bytes) => img.NativeImageFormat.sniff(bytes) ?? img.ImageFormat.sniff(bytes);

/// Opens a supported still image, applying the decoder's display orientation.
///
/// Other formats use [decodePortable]. Initialize once in the calling isolate.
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
Future<Uint8List> encodeRaster(img.Image image, {required OutputFormat format, int quality = 85}) async {
  RangeError.checkValueInInterval(quality, 1, 100, 'quality');
  if (image.width * image.height > maxPixels) throw const FormatException('Too many pixels');
  final request = switch (format) {
    .png => const img.NativePngEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, const img.PngEncodeOptions()),
    .jpg => const img.NativeJpegEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(_onWhite(image), img.JpegEncodeOptions(quality: quality)),
    .webp => const img.NativeWebPEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.WebPEncodeOptions(quality: quality)),
    .avif => const img.AvifEncoder(
      maxOutputBytes: maxOutputBytes,
    ).createRequest(image, img.AvifEncodeOptions(quality: quality)),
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
    .gif ||
    .apng ||
    .bmp ||
    .tga ||
    .exr ||
    .psd ||
    .psb ||
    .focale ||
    .xcf => throw ArgumentError('Use encodePortable for portable output'),
    .pdf => throw ArgumentError('Use the document worker for PDF'),
    .ico || .icns => throw ArgumentError('Use encodeIcon for icon output'),
    .fvector || .svg || .svgz => throw ArgumentError('Use tracePicture for vector output'),
  };
  return (await backend.executeAsync(request)).bytes;
}
