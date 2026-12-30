import 'dart:math' as math;
import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/projects.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:pdfcore/pdfcore.dart';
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

/// Places a raster at the same 96 dpi used when opening PDF pages.
///
/// Bound the RGB and alpha buffers even for a 24 MP image, whose entire
/// RGB plane would exceed PdfCore's default limit for a single stream.
Uint8List encodePdf(img.Image image) {
  if (image.width > maxPixels ~/ image.height) throw const FormatException('Too many pixels');
  const double pointsPerPixel = 72 / 96;
  final double width = image.width * pointsPerPixel;
  final int rowsPerStrip = math.max(1, (1024 * 1024) ~/ image.width);
  final PdfEditor editor = PdfEditor(document: PdfDocument.fromPages(pages: []));
  final Map<String, PdfReference> images = {};
  final List<PdfOperation> operations = [];
  for (int top = 0; top < image.height; top += rowsPerStrip) {
    final int rows = math.min(rowsPerStrip, image.height - top);
    final int start = top * image.width * 4;
    final String name = 'Im${images.length}';
    images[name] = editor.addRgbaImage(
      width: image.width,
      height: rows,
      rgba: Uint8List.sublistView(image.bytes, start, start + rows * image.width * 4),
    );
    // PDF positions each strip from the bottom of the page.
    final double bottom = (image.height - top - rows) * pointsPerPixel;
    operations.addAll([
      PdfOperation(operator: 'q'),
      PdfOperation(
        operator: 'cm',
        operands: [
          for (final num value in [width, 0, 0, rows * pointsPerPixel, 0, bottom]) PdfNumber(value: value),
        ],
      ),
      PdfOperation(
        operator: 'Do',
        operands: [PdfName(value: name)],
      ),
      PdfOperation(operator: 'Q'),
    ]);
  }
  editor.insertPage(
    page: PdfPageSource(
      width: width,
      height: image.height * pointsPerPixel,
      content: PdfContent.encode(operations),
      resources: PdfDictionary(values: {'XObject': PdfDictionary(values: images)}),
    ),
  );
  return const PdfCodec(limits: PdfLimits(maxFileBytes: maxOutputBytes)).encode(editor.document);
}
