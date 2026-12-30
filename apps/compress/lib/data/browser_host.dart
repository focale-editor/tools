import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_compress/application/batch.dart';
import 'package:focale_compress/data/image_codec.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/worker.dart';
import 'package:focale_tools/browser.dart';
import 'package:focale_tools/files.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:web/web.dart' as web;

/// Connects the picker and codecs without sending any user data off-device.
final class BrowserHost implements Host {
  /// Attaches once after Flutter starts.
  void listen(BatchController controller) => listenForFiles(controller.add);

  @override
  void choose() => chooseFiles();

  @override
  void display(bool visible) => displayTool(visible);

  @override
  void cancel() => interruptCodecs();

  @override
  void download(String name, Uint8List bytes) => downloadFile(name, bytes);

  @override
  Future<Result> process(SourceFile file, Options options, void Function() check) async {
    final Uint8List bytes = await file.read();
    check();
    await prepareCodecs();
    check();
    return processImage(bytes, options, check: check, resize: _resize);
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
    final web.Worker worker = web.Worker('compress_worker.js'.toJS);
    final Completer<Uint8List> result = Completer();
    try {
      worker.onmessage = ((web.MessageEvent event) {
        if (event.data == null) {
          result.completeError(Problem.archive);
        } else {
          result.complete((event.data as JSUint8Array).toDart);
        }
      }).toJS;
      worker.onerror = ((web.Event event) {
        if (!result.isCompleted) result.completeError(Problem.archive);
      }).toJS;
      worker.postMessage(
        [
          for (final file in files.entries) [file.key, file.value],
        ].jsify(),
      );
      return await result.future.timeout(const Duration(minutes: 1));
    } finally {
      worker.terminate();
    }
  }
}
