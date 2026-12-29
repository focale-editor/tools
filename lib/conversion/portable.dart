import 'dart:math' as math;
import 'dart:typed_data';

import 'package:compose/compose.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/photoshop.dart';
import 'package:focale_convert/shared/pixel_outline.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:psdkit/psdkit.dart';
import 'package:svgkit/svgkit.dart';

/// Whether the input carries the Photoshop file signature.
bool isPhotoshop(Uint8List input) => input.length >= 4 && ByteData.sublistView(input).getUint32(0) == 0x38425053;

/// Options for formats the portable worker can decode without native codecs.
const Map<img.ImageFormat, img.RasterDecodeOptions> _portableOptions = {
  img.ImageFormat.gif: img.GifDecodeOptions(maxPixels: maxPixels),
  img.ImageFormat.bmp: img.BmpDecodeOptions(maxPixels: maxPixels),
  img.ImageFormat.tga: img.TgaDecodeOptions(maxPixels: maxPixels),
  img.ImageFormat.ico: img.RasterDecodeOptions(maxPixels: maxPixels),
  img.ImageFormat.icns: img.RasterDecodeOptions(maxPixels: maxPixels),
};

/// Whether to send a raster to the portable worker.
bool usesPortableDecoder(img.ImageFormat? format) => _portableOptions.containsKey(format);

/// Builds an icon in the portable worker and reports its largest stored size.
(Uint8List, int, int) encodeIcon(img.Image image, OutputFormat format) {
  if (image.width * image.height > maxPixels) throw const FormatException('Too many pixels');
  final Uint8List bytes = switch (format) {
    .ico => img.encodeIco(image),
    .icns => img.encodeIcns(image),
    _ => throw ArgumentError.value(format, 'format', 'Expected an icon format'),
  };
  final img.DecodedImageMetadata metadata = img.inspectImage(bytes)!;
  return (bytes, metadata.width, metadata.height);
}

/// Reads the Photoshop header and resources without expanding the pixel planes.
PsdDocument readPhotoshop(Uint8List bytes) => PsdCodec.decode(
  bytes,
  options: const PsdReadOptions(
    lazyPixels: true,
    maxPixels: maxPixels,
    maxDecodedBytes: maxPixels * 8,
    maxTotalDecodedBytes: maxLayerBytes,
    maxLayers: maxLayers,
  ),
);

/// Photoshop can write a valid but blank placeholder instead of the artwork.
/// Older documents without version information can still have a real composite.
bool missingComposite(PsdDocument document) => switch (document.decodedImageResource(PsdImageResourceIds.versionInfo)) {
  PsdVersionInfo(:final hasRealMergedData) => !hasRealMergedData,
  _ => false,
};

/// Decodes a stored composite or a portable raster on the calling thread.
img.Image decodePortable(Uint8List bytes) {
  checkBytes(bytes);
  if (isPhotoshop(bytes)) {
    final PsdDocument document = readPhotoshop(bytes);
    // Conversion can start before the background inspection finishes.
    if (missingComposite(document)) {
      final Composition? scene = photoshopLayers(document);
      if (scene == null) throw const FormatException('Unsupported Photoshop layer stack.');
      final Uint8List rgba = scene.rgba8(width: document.width, height: document.height, maxPixels: maxPixels);
      return img.Image.fromRgba(width: document.width, height: document.height, bytes: rgba, copy: false);
    }
    final PsdRgbaImage merged = PsdPixels.decodeMerged(document);
    return img.Image.fromRgba(width: merged.width, height: merged.height, bytes: merged.bytes, copy: false);
  }
  final img.ImageFormat? format = img.ImageFormat.sniff(bytes);
  final img.RasterDecodeOptions? options = _portableOptions[format];
  if (format == null || options == null) throw const FormatException('Unsupported image');
  return img.ImageCodecRegistry.require(format).decode(bytes, decodeOptions: options);
}

/// Limits include decompressed XML as well as compressed input.
const SvgLimits _limits = SvgLimits(maxBytes: 8 * 1024 * 1024, maxNodes: 100000, maxDepth: 96);

/// Preserves SVG markup and switches its envelope without executing it.
///
/// The result is a document, not sanitized HTML. Never inline it in a page.
Uint8List transcodeSvg(Uint8List source, {required bool compressed}) {
  final SvgCodec codec = SvgCodec(compressed: compressed, limits: _limits);
  return codec.encode(codec.decode(source));
}

/// Prepares SVG for the browser's image renderer, which needs a pixel size.
///
/// Without absolute dimensions browsers pick different, tiny defaults. Use the
/// viewBox instead, scaled so its longest side is between 512 and 4096 pixels.
Uint8List sizeSvg(Uint8List source) {
  const SvgCodec codec = SvgCodec(compressed: false, limits: _limits);
  final SvgDocument document = codec.decode(source);
  final SvgViewBox? box;
  try {
    bool open(SvgLength? length) => length == null || length.unit == '%';
    box = open(document.width) && open(document.height) ? document.viewBox : null;
  } on FormatException {
    // Leave attributes that only the browser understands untouched.
    return codec.encode(document);
  }
  if (box == null || box.width <= 0 || box.height <= 0) return codec.encode(document);
  final double longest = math.max(box.width, box.height);
  final double scale = longest.clamp(512, 4096) / longest;
  final XmlDocument xml = document.xml;
  xml.rootElement
    ..setAttribute('width', '${math.max(1, (box.width * scale).round())}')
    ..setAttribute('height', '${math.max(1, (box.height * scale).round())}');
  return codec.encode(SvgDocument.fromXml(document: xml, limits: _limits));
}

/// Extracts closed, editable pixel contours shared by both vector writers.
PixelOutlineTracer traceOutline(img.Image image, int threshold) {
  RangeError.checkValueInInterval(threshold, 1, 254, 'threshold');
  final int w = image.width;
  final int h = image.height;
  if (w * h > maxPixels) throw const FormatException('Too many pixels');
  final Uint8List rgba = image.bytes;
  final Uint8List mask = Uint8List(w * h);
  for (int i = 0; i < mask.length; i++) {
    final int p = i * 4;
    final int alpha = rgba[p + 3];
    final double gray = rgba[p] * .2126 + rgba[p + 1] * .7152 + rgba[p + 2] * .0722;
    if ((255 - gray) * alpha >= (255 - threshold) * 255) mask[i] = 1;
  }
  int edges = 0;
  for (int i = 0; i < mask.length; i++) {
    if (mask[i] == 0) continue;
    final int sides =
        (i < w || mask[i - w] == 0 ? 1 : 0) |
        (i % w == w - 1 || mask[i + 1] == 0 ? 2 : 0) |
        (i >= mask.length - w || mask[i + w] == 0 ? 4 : 0) |
        (i % w == 0 || mask[i - 1] == 0 ? 8 : 0);
    // Keep occupancy in bit zero while storing the exposed sides.
    mask[i] = 1 | (sides << 1);
    edges += PixelOutlineTracer.edgesOf(sides);
    if (edges > 262144) throw const FormatException('Too many contour edges');
  }
  if (edges == 0) throw const FormatException('No dark pixels');
  final PixelOutlineTracer graph = PixelOutlineTracer(left: 0, top: 0, right: w, bottom: h, edges: edges);
  for (int i = 0; i < mask.length; i++) {
    final int sides = mask[i] >> 1;
    if (sides != 0) graph.add(i % w, i ~/ w, sides);
  }
  return graph;
}

/// Traces dark pixels into closed, editable SVG paths with transparent holes.
///
/// The threshold is evaluated against the appearance on white. Exact pixel
/// boundaries work best on small logos and high-contrast line drawings.
Uint8List tracePicture(img.Image image, {required int threshold, required bool compressed}) {
  final PixelOutlineTracer graph = traceOutline(image, threshold);
  final int w = image.width;
  final int h = image.height;
  final StringBuffer paths = StringBuffer();
  for (final List<String> contour in graph.contours((x, y) => '${x.toInt()} ${y.toInt()}')) {
    paths.write('M${contour.join(' ')}Z');
  }
  final SvgDocument document = SvgDocument.parse(
    source:
        '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h"><path fill-rule="evenodd" d="$paths"/></svg>',
    limits: _limits,
  );
  return SvgCodec(compressed: compressed, limits: _limits).encode(document);
}
