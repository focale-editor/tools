import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Only this build-time recipient can request the explicitly selected original.
const String _editorOrigin = String.fromEnvironment(
  'FOCALE_EDITOR_ORIGIN',
  defaultValue: 'https://web.focale-editor.app',
);

/// Opens a new editor tab and delivers a single File after its home screen is ready.
///
/// The payload is structured-cloned by the browser. The URL never carries a
/// filename, a blob URL or any part of the selected document.
Future<bool> editOriginal(web.File file) async {
  final web.Window? editor = web.window.open('$_editorOrigin/?from=focale-convert', '_blank');
  if (editor == null) return false;
  final Completer<bool> result = Completer();
  final JSFunction listener = ((web.MessageEvent event) {
    if (!event.source.strictEquals(editor).toDart ||
        event.origin != _editorOrigin ||
        !event.data.strictEquals('focale-convert:ready'.toJS).toDart ||
        result.isCompleted) {
      return;
    }
    editor.postMessage(file, _editorOrigin.toJS);
    result.complete(true);
  }).toJS;
  web.window.addEventListener('message', listener);
  try {
    return await result.future.timeout(const Duration(minutes: 1), onTimeout: () => false);
  } finally {
    web.window.removeEventListener('message', listener);
  }
}
