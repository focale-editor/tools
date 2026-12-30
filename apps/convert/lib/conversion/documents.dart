import 'dart:typed_data';

import 'package:compose/compose.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/xcf.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:xcfkit/xcfkit_compression.dart';

/// Looks for XCF headers or a named compressed document, avoiding SVGZ ambiguity.
bool isXcf(Uint8List bytes, String name) =>
    XcfCodec.matches(bytes) || RegExp(r'\.xcf\.(gz|bz2|xz)$', caseSensitive: false).hasMatch(name);

/// Opens the tile index, retaining its backing store until the worker exits.
XcfDocument readXcf(Uint8List bytes) {
  checkBytes(bytes);
  final Uint8List payload = XcfCodec.matches(bytes)
      ? bytes
      : XcfWrappedCodec.unwrap(bytes, maxInputBytes: maxInputBytes, maxOutputBytes: maxInputBytes);
  return XcfCodec.open(
    XcfMemoryInput(payload),
    options: const XcfReadOptions(
      maxInputBytes: maxInputBytes,
      maxPixels: maxPixels,
      maxDecodedBytes: maxLayerBytes,
      maxItems: maxLayers,
      maxDepth: maxLayerDepth,
    ),
  );
}

/// Produces a flat picture only if the visible stack is representable.
img.Image decodeXcf(Uint8List bytes) {
  final XcfDocument document = readXcf(bytes);
  final Composition scene =
      xcfLayers(document, maxWork: maxLayerWork) ?? (throw const FormatException('Unsupported XCF stack'));
  final Uint8List rgba = scene.rgba8(width: document.width, height: document.height, maxPixels: maxPixels);
  return img.Image.fromRgba(bytes: rgba, width: document.width, height: document.height, copy: false);
}

/// Both PDF documents and PDF-compatible Illustrator files contain this header.
bool isPdf(Uint8List bytes) =>
    bytes.length >= 5 && bytes[0] == 37 && bytes[1] == 80 && bytes[2] == 68 && bytes[3] == 70 && bytes[4] == 45;
