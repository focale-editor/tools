import 'dart:js_interop';

import 'package:focale_convert/conversion/raster.dart';
import 'package:web/web.dart' as web;

/// Worker factory installed on the page by ImcodecNative.
@JS('imcodecNativeCreateWorker')
external JSFunction _createWorker;

/// Worker running the native codecs, created again after an interruption.
web.Worker? _worker;

/// Shared preparation, retried after a failure.
Future<void>? _ready;

/// Prepares the codecs so that [interruptCodecs] can reach their worker.
Future<void> prepareCodecs() => _ready ??= _prepare().onError((Object error, StackTrace stack) {
  _ready = null;
  Error.throwWithStackTrace(error, stack);
});

/// Wraps the factory once, as soon as the package has installed it.
Future<void> _prepare() async {
  await initializeCodecs();
  final JSFunction create = _createWorker;
  _createWorker = ((JSString url) => _worker = create.callAsFunction(null, url) as web.Worker).toJS;
}

/// Aborts every native codec operation in progress.
///
/// ImcodecNative 0.2.12 has no cancellation. It handles a worker error by
/// terminating the worker, failing its requests and starting afresh next time.
void interruptCodecs() {
  _worker?.dispatchEvent(web.ErrorEvent('error', web.ErrorEventInit(message: 'Cancelled')));
  _worker = null;
}
