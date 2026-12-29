import 'dart:async';
import 'dart:developer';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:focale_convert/application/batch.dart';
import 'package:focale_convert/conversion/documents.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:focale_convert/conversion/projects.dart';
import 'package:focale_convert/conversion/raster.dart';
import 'package:focale_convert/conversion/thumbnail.dart';
import 'package:focale_convert/data/codec_worker.dart';
import 'package:focale_convert/data/document_rendering.dart';
import 'package:focale_convert/data/editor_handoff.dart';
import 'package:imcodec_native/imcodec_native.dart' show Image, ImageFormat, NativeImageFormat, inspectImage;
import 'package:web/web.dart' as web;

/// Connects the picker, paste and drop targets after the UI has initialized.
@JS('convertHost.attach')
external void _attach(JSFunction callback);

/// Returns focus to the landing page after clearing the queue.
@JS('convertHost.display')
external void _display(bool active);

/// Requests a picker in the current browser gesture.
@JS('convertHost.choose')
external void _choose();

/// Interoperates with the browser while keeping the files out of the DOM.
final class BrowserHost implements ConversionHost, PreviewHost {
  /// Completes with an error when the current conversion is cancelled.
  Completer<Never>? _cancellation;

  /// Only the original can affect the advice, never the converted preview.
  late final void Function(SourceFile) _foundTransparency;

  /// Serial inspection bounds memory even when more files arrive mid-batch.
  Future<void> _inspection = Future.value();

  /// Attaches one listener for the lifetime of the embedded application.
  void listen(BatchController controller) {
    _foundTransparency = controller.foundTransparency;
    _attach(
      ((JSArray<web.File> files) {
        final List<SourceFile> sources = [for (final web.File file in files.toDart) _source(file)];
        controller.add(sources);
        _inspection = _inspection.then((_) => _inspectSources(controller, sources));
      }).toJS,
    );
  }

  /// Skips removed files and isolates inspection failures to one original.
  Future<void> _inspectSources(BatchController controller, List<SourceFile> sources) async {
    for (final SourceFile source in sources) {
      if (!controller.contains(source) || source.size > maxInputBytes) continue;
      try {
        final Set<SourceFeature> features = await _inspect(await source.read(), source.name);
        controller.inspected(source, features);
      } on Object catch (error) {
        // Unsupported headers must not prevent a preview or conversion.
        log('Could not inspect image (${error.runtimeType}).', name: 'convert');
      }
    }
  }

  /// Concurrent inspection and preview can share the same in-flight read.
  SourceFile _source(web.File file) {
    Future<Uint8List>? pending;
    return SourceFile(
      name: file.name,
      size: file.size,
      edit: () => editOriginal(file),
      read: () => pending ??= file
          .arrayBuffer()
          .toDart
          .then((buffer) => buffer.toDart.asUint8List())
          .whenComplete(() => pending = null),
    );
  }

  /// Uses the portable worker for animation and metadata parsing.
  Future<Set<SourceFeature>> _inspect(Uint8List bytes, String name) async {
    checkBytes(bytes);
    if (isCameraFile(name)) return {SourceFeature.highDepth};
    if (isPdf(bytes)) return {SourceFeature.page};
    if (isVectorProject(bytes)) return {SourceFeature.artwork};
    if (isProject(bytes) || isXcf(bytes, name)) return {SourceFeature.layers};
    final ImageFormat? format = rasterFormat(bytes);
    if (format is NativeImageFormat || format == ImageFormat.jpegXl || format == ImageFormat.openExr) {
      await prepareCodecs();
      return metadataFeatures(inspectImage(bytes));
    }
    if (format == null && !isPhotoshop(bytes)) {
      // The decoder validates the document before displaying the result.
      return {SourceFeature.vector};
    }
    if (format == ImageFormat.ico || format == ImageFormat.icns || format == ImageFormat.qoi) return {};
    final Product result = await _work(['inspect', bytes]);
    return {for (final int index in result.bytes) SourceFeature.values[index]};
  }

  /// Records the actual alpha samples while the original is already decoded.
  void _checkTransparency(SourceFile source, Image image) {
    if (hasTransparency(image)) _foundTransparency(source);
  }

  @override
  void choose() => _choose();

  @override
  void display(bool active) => _display(active);

  @override
  void download(String name, Uint8List bytes) {
    final String url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
    final web.HTMLAnchorElement anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = name;
    anchor.click();
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }

  @override
  Future<Uint8List> archive(List<Entry> files) async => (await _work([
    'zip',
    for (final item in files) [item.name, item.product!.bytes],
  ])).bytes;

  @override
  void cancel() {
    final Completer<Never>? cancellation = _cancellation;
    if (cancellation == null || cancellation.isCompleted) return;
    cancellation.completeError(StateError('Cancelled'));
    interruptCodecs();
  }

  @override
  Future<Product> convert(SourceFile source, Settings settings) {
    final Completer<Never> cancellation = _cancellation = Completer();
    return Future.any([_convert(source, settings, cancellation), cancellation.future]);
  }

  /// Converts one file, starting no further step once cancelled.
  Future<Product> _convert(SourceFile source, Settings settings, Completer<Never> cancellation) async {
    void check() {
      if (cancellation.isCompleted) throw StateError('Cancelled');
    }

    final Uint8List bytes = await source.read();
    check();
    checkBytes(bytes);
    final OutputFormat output = settings.format;
    final bool compress = output == OutputFormat.svgz;
    if (output.vector && output != .fvector && isVectorProject(bytes)) {
      return _work(['artwork', bytes, compress], cancellation);
    }
    if (output.vector &&
        output != .fvector &&
        !isProject(bytes) &&
        !isCameraFile(source.name) &&
        !isPdf(bytes) &&
        !isXcf(bytes, source.name) &&
        !isPhotoshop(bytes) &&
        rasterFormat(bytes) == null) {
      return _work(['svg', bytes, compress], cancellation);
    }
    if (output.animation && const {ImageFormat.gif, ImageFormat.png, ImageFormat.webp}.contains(rasterFormat(bytes))) {
      final Product movie = await _work(['animation', bytes, output.name], cancellation);
      check();
      if (movie.bytes.isNotEmpty) return movie;
    }
    final Image image = await _decode(
      bytes,
      name: source.name,
      cancellation: cancellation,
      iconLimit: output.iconLimit,
    );
    check();
    _checkTransparency(source, image);
    if (output == .fvector) {
      return _work(['fvector', image.bytes, image.width, image.height, settings.threshold], cancellation);
    }
    if (output == OutputFormat.pdf) return _work(['pdf', image.bytes, image.width, image.height], cancellation);
    if (output.portable) return _work(['encode', image.bytes, image.width, image.height, output.name], cancellation);
    if (output.iconLimit != null) {
      return _work(['icon', image.bytes, image.width, image.height, output.name], cancellation);
    }
    if (output.vector) {
      return _work(['trace', image.bytes, image.width, image.height, settings.threshold, compress], cancellation);
    }
    await prepareCodecs();
    check();
    final Uint8List encoded = await encodeRaster(image, format: output, quality: settings.quality);
    return (bytes: encoded, width: image.width, height: image.height);
  }

  @override
  Future<Uint8List> preview(SourceFile source, Product? product) async {
    final Image image = await _decode(product?.bytes ?? await source.read(), name: product == null ? source.name : '');
    if (product == null) _checkTransparency(source, image);
    return thumbnail(image);
  }

  /// Detects the payload by signature for both the preview and conversion.
  Future<Image> _decode(Uint8List bytes, {required String name, Completer<Never>? cancellation, int? iconLimit}) async {
    checkBytes(bytes);
    if (isCameraFile(name)) return developRaw(bytes);
    if (isPdf(bytes)) return renderPdf(bytes, iconLimit: iconLimit);
    if (isVectorProject(bytes)) {
      final Product svg = await _work(['artwork', bytes, false], cancellation);
      return _render(svg.bytes, iconLimit: iconLimit);
    }
    final bool project = isProject(bytes);
    final bool xcf = isXcf(bytes, name);
    final ImageFormat? format = rasterFormat(bytes);
    if (project || xcf || isPhotoshop(bytes) || usesPortableDecoder(format)) {
      final Product result = await _work([
        project
            ? 'focale'
            : xcf
            ? 'xcf'
            : 'decode',
        bytes,
      ], cancellation);
      return Image.fromRgba(width: result.width, height: result.height, bytes: result.bytes, copy: false);
    }
    if (format == null) {
      final Product svg = await _work(['size', bytes], cancellation);
      return _render(svg.bytes, iconLimit: iconLimit);
    }
    await prepareCodecs();
    return decodeRaster(bytes, format);
  }

  /// Accepts SVG only as an image resource. Never inserts user markup into HTML.
  Future<Image> _render(Uint8List svg, {int? iconLimit}) async {
    final web.Blob blob = web.Blob([svg.toJS].toJS, web.BlobPropertyBag(type: 'image/svg+xml'));
    final String url = web.URL.createObjectURL(blob);
    try {
      final web.HTMLImageElement image = web.HTMLImageElement()..src = url;
      await image.decode().toDart.timeout(const Duration(seconds: 15));
      final int w = image.naturalWidth;
      final int h = image.naturalHeight;
      if (w <= 0 || h <= 0 || w * h > maxPixels || w > 16384 || h > 16384) {
        throw Problem.unsupported;
      }
      // Render scalable artwork at the icon's largest resolution, even when
      // the SVG specifies e.g. 16 CSS pixels. Never upscale raster sources.
      final double scale = iconLimit == null ? 1 : iconLimit / math.max(w, h);
      final int width = math.max(1, (w * scale).round());
      final int height = math.max(1, (h * scale).round());
      final web.HTMLCanvasElement canvas = web.HTMLCanvasElement()
        ..width = width
        ..height = height;
      final web.CanvasRenderingContext2D context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      context.drawImage(image, 0, 0, width.toDouble(), height.toDouble());
      final Uint8ClampedList data = context.getImageData(0, 0, width, height).data.toDart;
      return Image.fromRgba(bytes: Uint8List.sublistView(data), width: width, height: height, copy: false);
    } finally {
      web.URL.revokeObjectURL(url);
    }
  }

  /// Bounds both the lifetime and memory retained by a portable codec job.
  Future<Product> _work(List<Object> request, [Completer<Never>? cancellation]) async {
    final web.Worker worker = web.Worker('convert_worker.js'.toJS);
    final Completer<Product> result = Completer();
    try {
      worker.onmessage = ((web.MessageEvent event) {
        if (result.isCompleted) return;
        if (event.data == null) {
          result.completeError(request.first == 'trace' ? Problem.trace : Problem.unsupported);
          return;
        }
        final List<JSAny?> values = (event.data as JSArray).toDart;
        result.complete((
          bytes: (values[0] as JSUint8Array).toDart,
          width: (values[1] as JSNumber).toDartInt,
          height: (values[2] as JSNumber).toDartInt,
        ));
      }).toJS;
      worker.onerror = ((web.Event event) {
        if (!result.isCompleted) result.completeError(Problem.unsupported);
      }).toJS;
      worker.postMessage(request.jsify());
      return await Future.any([result.future, ?cancellation?.future]).timeout(const Duration(minutes: 1));
    } finally {
      worker.terminate();
    }
  }
}
