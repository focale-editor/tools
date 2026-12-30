import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_tools/files.dart';
import 'package:web/web.dart' as web;

/// Packages the completed files without blocking the comparison view.
void main() {
  final web.DedicatedWorkerGlobalScope scope = globalContext as web.DedicatedWorkerGlobalScope;
  scope.onmessage = ((web.MessageEvent event) {
    try {
      final List<Object?> items = event.data.dartify() as List<Object?>;
      final Uint8List bytes = packFiles([
        for (final item in items.cast<List<Object?>>()) (item[0] as String, item[1] as Uint8List),
      ]);
      scope.postMessage(bytes.toJS, [bytes.buffer.toJS].toJS);
    } on Object {
      scope.postMessage(null);
    }
  }).toJS;
}
