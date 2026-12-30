import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_compress/data/indexed_png.dart';
import 'package:focale_tools/files.dart';
import 'package:web/web.dart' as web;

/// Reduces PNG palettes or packages completed files without blocking the comparison view.
void main() {
  final web.DedicatedWorkerGlobalScope scope = globalContext as web.DedicatedWorkerGlobalScope;
  scope.onmessage = ((web.MessageEvent event) {
    try {
      final List<Object?> items = event.data.dartify() as List<Object?>;
      if (items.first == 'png') {
        final int target = items[5] as int;
        final PalettePng png = encodePalettePng(
          items[1] as Uint8List,
          items[2] as int,
          items[3] as int,
          items[4] as int,
          target == 0 ? null : target,
        );
        scope.postMessage([png.bytes.toJS, png.colors.toJS].toJS, [png.bytes.buffer.toJS].toJS);
        return;
      }
      final Uint8List bytes = packFiles([
        for (final item in items.skip(1).cast<List<Object?>>()) (item[0] as String, item[1] as Uint8List),
      ]);
      scope.postMessage(bytes.toJS, [bytes.buffer.toJS].toJS);
    } on Object {
      scope.postMessage(null);
    }
  }).toJS;
}
