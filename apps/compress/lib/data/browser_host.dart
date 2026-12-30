import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_compress/application/batch.dart';
import 'package:focale_compress/data/image_codec.dart';
import 'package:focale_compress/data/indexed_png.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/worker.dart';
import 'package:focale_tools/browser.dart';
import 'package:focale_tools/files.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:web/web.dart' as web;

/// Connects the picker and codecs without sending any user data off-device.
final class BrowserHost implements Host {
  /// Stops a pending palette search immediately when settings change.
  Completer<Never>? _paletteJob;

  /// Attaches once after Flutter starts.
  void listen(BatchController controller) => listenForFiles(controller.add);

  @override
  void choose() => chooseFiles();

  @override
  void display(bool visible) => displayTool(visible);

  @override
  void cancel() {
    interruptCodecs();
    _paletteJob?.completeError(StateError('Cancelled'));
    _paletteJob = null;
  }

  @override
  void download(String name, Uint8List bytes) => downloadFile(name, bytes);

  @override
  Future<Result> process(SourceFile file, Options options, void Function() check) async {
    final Uint8List bytes = await file.read();
    check();
    await prepareCodecs();
    check();
    return processImage(bytes, options, check: check, resize: _resize, palette: _palette);
  }

  /// Keeps quantization and all size trials for one resolution in one worker.
  Future<PalettePng> _palette(img.Image source, int maximum, int? targetBytes) async {
    final Completer<Never> job = _paletteJob = Completer();
    try {
      final JSAny? reply = await runWorker('compress_worker.js', [
        'png',
        source.bytes,
        source.width,
        source.height,
        maximum,
        targetBytes ?? 0,
      ], cancellation: job.future);
      if (reply == null) throw Problem.unsupported;
      final List<JSAny?> values = (reply as JSArray).toDart;
      return (bytes: (values[0] as JSUint8Array).toDart, colors: (values[1] as JSNumber).toDartInt);
    } finally {
      if (_paletteJob == job) _paletteJob = null;
    }
  }

  /// The browser resamples from the original in premultiplied alpha space.
  Future<img.Image> _resize(img.Image source, int width, int height) async {
    final web.ImageData data = web.ImageData(Uint8ClampedList.sublistView(source.bytes).toJS, source.width);
    final web.ImageBitmap original = await web.window.createImageBitmap(data).toDart;
    try {
      final web.HTMLCanvasElement canvas = web.HTMLCanvasElement()
        ..width = width
        ..height = height;
      final web.CanvasRenderingContext2D context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      context.imageSmoothingQuality = 'high';
      context.drawImage(original, 0, 0, width.toDouble(), height.toDouble());
      final Uint8ClampedList pixels = context.getImageData(0, 0, width, height).data.toDart;
      return img.Image.fromRgba(width: width, height: height, bytes: Uint8List.sublistView(pixels), copy: false);
    } finally {
      original.close();
    }
  }

  @override
  Future<Uint8List> archive(Map<String, Uint8List> files) async {
    final JSAny? reply = await runWorker('compress_worker.js', [
      'zip',
      for (final file in files.entries) [file.key, file.value],
    ]);
    if (reply == null) throw Problem.archive;
    return (reply as JSUint8Array).toDart;
  }
}
