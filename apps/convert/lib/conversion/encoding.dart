import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/projects.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:psdkit/psdkit.dart';
import 'package:xcfkit/xcfkit.dart';

/// Limits the live canvases and the complete sequence independently of file size.
const anim.AnimationDecodeOptions animationLimits = anim.AnimationDecodeOptions(
  maxCanvasPixels: maxPixels,
  maxEncodedBytes: maxInputBytes,
  maxDecodedBytes: 192 * 1024 * 1024,
  maxFrames: 500,
);

/// Converts every frame when both containers support animation.
///
/// Static images continue to use their normal encoder. An animation that
/// exceeds the budget fails instead of silently turning into one frame.
(Uint8List, int, int)? transcodeAnimation(Uint8List bytes, OutputFormat output) {
  checkBytes(bytes);
  if (!output.animation || anim.animationFormat(bytes) == null) return null;
  final anim.AnimationInfo? info = anim.inspectAnimation(bytes, options: animationLimits);
  if (info == null || !info.isAnimated) return null;
  final anim.RasterAnimation sequence = anim.decodeAnimation(bytes, options: animationLimits);
  return (
    anim.encodeAnimation(
      sequence,
      format: anim.AnimationFormat.values.byName(output.name),
      maxOutputBytes: maxOutputBytes,
    ),
    sequence.width,
    sequence.height,
  );
}

/// Writes one editable pixel layer and the matching merged image.
Uint8List _photoshop(img.Image image, PsdVersion version) {
  final List<Uint8List> planes = PsdPixels.encodeRgb(
    PsdRgbaImage(width: image.width, height: image.height, bytes: image.bytes),
  );
  return PsdCodec.encode(
    PsdDocument(
      version: version,
      width: image.width,
      height: image.height,
      channels: 4,
      depth: 8,
      colorMode: .rgb,
      layers: [
        PsdLayer(
          name: 'Image',
          rectangle: PsdRectangle.fromSize(width: image.width, height: image.height),
          channels: [for (int i = 0; i < 4; i++) PsdChannel(id: i == 3 ? -1 : i, data: planes[i])],
        ),
      ],
      mergedImage: planes,
      mergedTransparency: true,
    ),
  );
}

/// Encodes straight RGBA in the portable browser worker.
Uint8List encodePortable(img.Image image, OutputFormat format) {
  if (image.width > maxPixels ~/ image.height) throw const FormatException('Too many pixels');
  final Uint8List result = switch (format) {
    .focale => encodeProject(image),
    .bmp => img.encodeBmp(image),
    .gif => img.encodeGif(image),
    .tga => img.encodeTga(image),
    .exr => img.encodeOpenExr(image),
    .apng => anim.encodeAnimation(
      anim.RasterAnimation(
        width: image.width,
        height: image.height,
        frames: [anim.RasterAnimationFrame(image: image, duration: const Duration(milliseconds: 100))],
      ),
      format: .apng,
      maxOutputBytes: maxOutputBytes,
    ),
    .psd || .psb => _photoshop(image, format == .psd ? .psd : .psb),
    .xcf => XcfCodec.encode(
      XcfDocument(
        width: image.width,
        height: image.height,
        layers: [XcfLayer.rgba(name: 'Image', width: image.width, height: image.height, pixels: image.bytes)],
      ),
      options: const XcfWriteOptions(maxOutputBytes: maxOutputBytes),
    ),
    _ => throw ArgumentError.value(format, 'format'),
  };
  if (result.length > maxOutputBytes) throw const FormatException('Output too large');
  return result;
}

/// Places a raster at the same physical size used when opening PDF pages.
Future<Uint8List> encodePdf(img.Image image) async {
  if (image.width > maxPixels ~/ image.height) throw const FormatException('Too many pixels');
  final pdf.Document document = pdf.Document();
  final pdf.RawImage pixels = pdf.RawImage(bytes: image.bytes, width: image.width, height: image.height);
  document.addPage(
    pdf.Page(
      pageFormat: PdfPageFormat(image.width * .75, image.height * .75, marginAll: 0),
      build: (_) => pdf.Image(pixels, fit: pdf.BoxFit.fill, width: image.width * .75, height: image.height * .75),
    ),
  );
  final Uint8List bytes = await document.save();
  if (bytes.length > maxOutputBytes) throw const FormatException('Output too large');
  return bytes;
}
