import 'dart:js_interop';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:imcodec/imcodec.dart' show Image;
import 'package:web/web.dart' as web;

/// Runs one portable operation per dedicated worker. No DOM is available here.
void main() {
  final web.DedicatedWorkerGlobalScope scope = globalContext as web.DedicatedWorkerGlobalScope;
  scope.onmessage = ((web.MessageEvent event) {
    try {
      final List<Object?> args = event.data.dartify() as List<Object?>;
      final (Uint8List bytes, int width, int height) = _perform(args);
      final JSUint8Array data = bytes.toJS;
      scope.postMessage([data, width.toJS, height.toJS].toJS, [bytes.buffer.toJS].toJS);
    } on Object {
      scope.postMessage(null);
    }
  }).toJS;
}

/// Returns exact buffer views for transfer back to the main thread.
(Uint8List, int, int) _perform(List<Object?> args) {
  if (args.first == 'zip') {
    final Archive archive = Archive();
    for (final Object? item in args.skip(1)) {
      final List<Object?> entry = item as List<Object?>;
      archive.addFile(ArchiveFile.bytes(entry[0] as String, entry[1] as Uint8List)..compression = CompressionType.none);
    }
    return (ZipEncoder().encodeBytes(archive), 0, 0);
  }
  final Uint8List source = args[1] as Uint8List;
  switch (args.first) {
    case 'inspect':
      return (Uint8List.fromList([for (final feature in inspectSource(source)) feature.index]), 0, 0);
    case 'svg':
      return (transcodeSvg(source, compressed: args[2] as bool), 0, 0);
    case 'size':
      return (sizeSvg(source), 0, 0);
    case 'icon':
    case 'trace':
      final Image image = Image.fromRgba(bytes: source, width: args[2] as int, height: args[3] as int, copy: false);
      if (args.first == 'icon') return encodeIcon(image, OutputFormat.values.byName(args[4] as String));
      return (tracePicture(image, threshold: args[4] as int, compressed: args[5] as bool), image.width, image.height);
    case 'decode':
      final Image image = decodePortable(source);
      return (image.bytes, image.width, image.height);
    default:
      throw const FormatException('Unknown operation');
  }
}
