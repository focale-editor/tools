import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_convert/conversion/limits.dart';
import 'package:imcodec/imcodec.dart';
import 'package:rawkit/rawkit.dart';

/// Renders only the first PDF page. The host resolves all PDF.js assets locally.
@JS('convertHost.pdf')
external JSPromise<JSArray<JSAny?>> _pdf(JSUint8Array data, JSNumber maxPixels, JSNumber edge);

/// Renders a PDF or a PDF-compatible Illustrator file on a bounded canvas.
Future<Image> renderPdf(Uint8List bytes, {int? iconLimit}) async {
  final List<JSAny?> result = (await _pdf(bytes.toJS, maxPixels.toJS, (iconLimit ?? 0).toJS).toDart).toDart;
  return Image.fromRgba(
    bytes: (result[0] as JSUint8Array).toDart,
    width: (result[1] as JSNumber).toDartInt,
    height: (result[2] as JSNumber).toDartInt,
    copy: false,
  );
}

/// Develops a camera negative with the standard RawKit settings and orientation.
Future<Image> developRaw(Uint8List bytes) async {
  checkBytes(bytes);
  final RawDocument document = await RawDocument.openMemory(bytes);
  try {
    final RawMetadata meta = document.metadata;
    if (meta.height <= 0 || meta.width <= 0 || meta.width > maxPixels ~/ meta.height) {
      throw const FormatException('RAW exceeds the pixel limit');
    }
    final RawImage image = await document.render(RawDevelopSettings.defaults, bitDepth: RawBitDepth.uint8);
    if (image.width > maxPixels ~/ image.height) throw const FormatException('RAW exceeds the pixel limit');
    return Image.fromRgba(bytes: image.toRgba8(), width: image.width, height: image.height, copy: false);
  } finally {
    await document.close();
  }
}
