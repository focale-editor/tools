import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:web/web.dart' as web;

/// Receives the queued selection as soon as Flutter is ready.
@JS('bookletHost.attach')
external void _attach(JSFunction callback);

/// Returns to the landing page when the file is closed.
@JS('bookletHost.display')
external void _display(bool active);

/// Opens an additional PDF from the user's click.
@JS('bookletHost.choose')
external void _choose();

/// Rasterizes one side for display only.
@JS('bookletHost.render')
external JSPromise<JSUint8Array> _render(JSUint8Array bytes);

/// Bridges the static picker, the PDF worker and local downloads.
final class BrowserHost implements Host {
  /// Preferences never contain file names, content, IDs or page selections.
  static const String _key = 'focale-booklet.print.v1';

  /// Falls back to defaults for stale settings or blocked browser storage.
  Preferences? load() {
    try {
      final String? raw = web.window.localStorage.getItem(_key);
      if (raw == null) return null;
      final Map<String, dynamic> data = jsonDecode(raw) as Map<String, dynamic>;
      final Layout layout = Layout.fromMap(data);
      return layout.valid ? (layout: layout, manual: data['manual'] as bool) : null;
    } on Object {
      return null;
    }
  }

  /// Storage is optional, including in private browsing sessions.
  void remember(Preferences? settings) {
    try {
      if (settings == null) {
        web.window.localStorage.removeItem(_key);
      } else {
        web.window.localStorage.setItem(_key, jsonEncode({...settings.layout.toMap(), 'manual': settings.manual}));
      }
    } on Object {
      // Continue with the in-memory settings if storage is disabled.
    }
  }

  /// One worker per open collection.
  web.Worker? _worker;

  /// Message identifiers distinguish concurrent previews from downloads.
  int _sequence = 0;

  /// Awaiting replies, including those cancelled on replacement.
  final Map<int, Completer<List<JSAny?>>> _pending = {};

  /// Informed when the worker stops unexpectedly.
  late final SourceController _controller;

  /// Attaches once when Flutter starts.
  void listen(SourceController controller) {
    _controller = controller;
    _attach(
      ((JSArray<web.File> selection) {
        final List<web.File> files = selection.toDart;
        controller.add([
          for (final web.File file in files)
            (
              name: file.name,
              size: file.size,
              read: () async => (await file.arrayBuffer().toDart).toDart.asUint8List(),
            ),
        ]);
      }).toJS,
    );
  }

  @override
  void display(bool visible) {
    fit(0);
    _display(visible);
  }

  @override
  void fit(int minimumHeight) {
    final web.HTMLElement host = web.document.getElementById('host') as web.HTMLElement;
    final String height = '${minimumHeight}px';
    if (host.style.minHeight != height) host.style.minHeight = height;
  }

  @override
  void close() {
    _worker?.terminate();
    _worker = null;
    for (final Completer<List<JSAny?>> pending in _pending.values) {
      pending.completeError(StateError('Closed document.'));
    }
    _pending.clear();
  }

  @override
  void choose() => _choose();

  @override
  void discard(int id) => _worker?.postMessage([0, 'discard', id].jsify());

  /// Releases a crashed or stalled worker together with its documents.
  void _stop(web.Worker worker) {
    if (worker != _worker) return;
    close();
    _controller.lose();
  }

  /// Installs the message handlers once for the lifetime of a collection.
  void _start() {
    final web.Worker worker = _worker = web.Worker('booklet_worker.js'.toJS);
    worker.onmessage = ((web.MessageEvent event) {
      final List<JSAny?> result = (event.data as JSArray).toDart;
      final Completer<List<JSAny?>>? pending = _pending.remove((result.first as JSNumber).toDartInt);
      if (result.length == 1) {
        pending?.completeError(const FormatException('Cannot process PDF.'));
      } else {
        pending?.complete(result);
      }
    }).toJS;
    worker.onerror = ((web.Event event) => _stop(worker)).toJS;
  }

  @override
  Future<DocumentInfo> open(int id, Uint8List bytes) async {
    if (_worker == null) _start();
    final List<JSAny?> result = await _request(['open', id, bytes], transfer: bytes);
    return (pages: (result[1] as JSNumber).toDartInt, annotations: (result[2] as JSBoolean).toDart);
  }

  /// Bounds slow or malformed jobs and releases the worker on timeout.
  Future<List<JSAny?>> _request(List<Object?> message, {Uint8List? transfer}) async {
    final web.Worker worker = _worker ?? (throw StateError('Closed document.'));
    final int id = ++_sequence;
    final Completer<List<JSAny?>> pending = _pending[id] = Completer();
    try {
      worker.postMessage([id, ...message].jsify(), [if (transfer != null) transfer.buffer.toJS].toJS);
      return await pending.future.timeout(const Duration(seconds: 90));
    } on TimeoutException {
      _stop(worker);
      rethrow;
    } finally {
      _pending.remove(id);
    }
  }

  /// Requests the same PDF program for both preview and printing.
  Future<Uint8List> _pdf(Job job, Output output, [int? preview]) async {
    final String operation = job.proof
        ? 'proof'
        : preview == null && job.zip
        ? 'zip'
        : preview != null && job.reading
        ? 'read'
        : 'export';
    final List<JSAny?> reply = await _request([
      operation,
      job.layout.toMap(),
      output.name,
      preview,
      [
        for (final section in job.sections) [section.id, section.range],
      ],
      job.manual,
    ]);
    return (reply[1] as JSUint8Array).toDart;
  }

  @override
  Future<Uint8List> preview(Job job, int index) async {
    final Uint8List bytes = await _pdf(job, .duplex, index);
    return (await _render(bytes.toJS).toDart).toDart;
  }

  @override
  Future<Uint8List> thumbnails(int id, int start) async {
    final List<JSAny?> reply = await _request(['thumbnails', id, start]);
    return (await _render(reply[1] as JSUint8Array).toDart).toDart;
  }

  @override
  Future<void> save(String name, Job job, Output output) async {
    final Uint8List bytes = await _pdf(job, output);
    final String url = web.URL.createObjectURL(
      web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: job.zip ? 'application/zip' : 'application/pdf')),
    );
    final web.HTMLAnchorElement anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = name;
    anchor.click();
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }
}
