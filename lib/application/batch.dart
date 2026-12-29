import 'dart:developer';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/portable.dart';

/// Browser files are read only as their turn arrives in the queue.
final class SourceFile {
  /// Display name supplied by the operating system.
  final String name;

  /// Encoded input length in bytes.
  final int size;

  /// Loads a fresh buffer without retaining it in the document list.
  final Future<Uint8List> Function() read;

  /// Requests an explicit handoff of the original file to the editor.
  final Future<bool> Function()? edit;

  /// Creates a lazy source, including for clipboard images.
  const SourceFile({required this.name, required this.size, required this.read, this.edit});

  /// Identifies SVG settings for the user before reading the file.
  bool get vector => RegExp(r'\.svgz?$', caseSensitive: false).hasMatch(name);
}

/// A conversion ready for download.
typedef Product = ({Uint8List bytes, int width, int height});

/// Failures with distinct user remedies.
enum Problem {
  /// Too many input files or a single source over the limit.
  limit,

  /// File is damaged or exceeds a codec limit.
  unsupported,

  /// Contours are too complex or the threshold discarded every pixel.
  trace,

  /// Batch needs to be split to fit available memory.
  output,

  /// The requested editor window could not accept this file.
  edit,

  /// Individual downloads remain available.
  archive,
}

/// Immutable user settings, captured once for the whole queue.
typedef Settings = ({OutputFormat format, int quality, int threshold});

/// One lazy input and its corresponding result or error.
typedef Entry = ({SourceFile source, String name, Product? product, Problem? problem});

/// Optional bounded previews supplied by a capable host.
abstract interface class PreviewHost {
  /// Returns a PNG preview of the source or its encoded result.
  Future<Uint8List> preview(SourceFile source, Product? product);
}

/// A settings change can reuse the original preview until new bytes are ready.
final previewProvider = FutureProvider.autoDispose.family<Uint8List?, (SourceFile, Product?)>((ref, request) async {
  final ConversionHost host = ref.watch(hostProvider);
  if (host is! PreviewHost) return null;
  final (SourceFile source, Product? product) = request;
  if ((product?.bytes.length ?? source.size) > 8 * 1024 * 1024) return null;
  return (host as PreviewHost).preview(source, product);
});

/// Host operations separated from the queue for headless tests.
abstract interface class ConversionHost {
  /// Converts one input into a flat picture or a vector document.
  Future<Product> convert(SourceFile source, Settings settings);

  /// Opens the system picker.
  void choose();

  /// Presents the page picker or the Flutter workspace.
  void display(bool active);

  /// Downloads one output.
  void download(String name, Uint8List bytes);

  /// Packages successful outputs off the UI thread.
  Future<Uint8List> archive(List<Entry> files);
}

/// Supplied by the browser or a test.
final hostProvider = Provider<ConversionHost>((ref) => throw StateError('Missing conversion host'));

/// Output selected by the current landing page.
final defaultFormatProvider = Provider<OutputFormat>((ref) => OutputFormat.webp);

/// Observable conversion queue.
final batchProvider = NotifierProvider<BatchController, Batch>(BatchController.new);

/// Current queue, options and progress.
final class Batch {
  /// Selected inputs in their original order.
  final List<Entry> files;

  /// Output options shared by the batch.
  final Settings settings;

  /// Index being processed, or the file count while packing.
  final int? working;

  /// Whether to finish after the current file.
  final bool stopping;

  /// Optional problem affecting the whole batch.
  final Problem? warning;

  /// Captures a queue revision.
  const Batch({required this.settings, this.files = const [], this.working, this.stopping = false, this.warning});

  /// Only completed items are offered for download.
  List<Entry> get results => files.where((file) => file.product != null).toList();
}

/// Keeps names unique across different sources and safe in a ZIP.
List<Entry> _queue(Iterable<SourceFile> files, OutputFormat format, {List<Entry> existing = const []}) {
  final Set<String> used = {for (final item in existing) item.name.toLowerCase()};
  return files
      .map((source) {
        final String stem = source.name
            .split(RegExp(r'[/\\]'))
            .last
            .replaceFirst(RegExp(r'\.[^.]*$'), '')
            .replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_')
            .trim();
        final String base = stem.replaceFirst(RegExp(r'^\.+'), '').trim();
        final String root = base.isEmpty ? 'image' : base;
        String name = '$root.${format.name}';
        int index = 2;
        while (!used.add(name.toLowerCase())) {
          name = '$root (${index++}).${format.name}';
        }
        final Entry entry = (
          source: source,
          name: name,
          product: null,
          problem: source.size > maxInputBytes ? Problem.limit : null,
        );
        return entry;
      })
      .toList(growable: false);
}

/// Owns the serial queue and prevents stale outputs after any settings change.
final class BatchController extends Notifier<Batch> {
  @override
  Batch build() => Batch(settings: (format: ref.watch(defaultFormatProvider), quality: 85, threshold: 128));

  /// Adds sources without reading their content. Rejects oversized batches visibly.
  void add(List<SourceFile> files) {
    if (state.working != null || files.isEmpty) return;
    final int count = state.files.length + files.length;
    state = Batch(
      settings: state.settings,
      files: [
        ...state.files,
        ..._queue(files.take(20 - state.files.length), state.settings.format, existing: state.files),
      ],
      warning: count > 20 ? Problem.limit : null,
    );
    ref.read(hostProvider).display(true);
  }

  /// Drops one item or clears the entire workspace.
  void remove([int? index]) {
    if (state.working != null) return;
    final List<Entry> remaining = index == null ? [] : (state.files.toList()..removeAt(index));
    state = Batch(settings: state.settings, files: remaining);
    ref.read(hostProvider).display(remaining.isNotEmpty);
  }

  /// Invalidates downloads if the user requests a different output.
  void configure({OutputFormat? format, int? quality, int? threshold}) {
    if (state.working != null) return;
    final Settings current = state.settings;
    final Settings next = (
      format: format ?? current.format,
      quality: quality ?? current.quality,
      threshold: threshold ?? current.threshold,
    );
    if (next == current) return;
    state = Batch(settings: next, files: _queue(state.files.map((entry) => entry.source), next.format));
  }

  /// Stops before the next file without losing previous results.
  void stop() {
    if (state.working != null) {
      state = Batch(settings: state.settings, files: state.files, working: state.working, stopping: true);
    }
  }

  /// Runs one conversion at a time and isolates failures to the affected item.
  Future<void> run() async {
    if (state.working != null) return;
    final ConversionHost host = ref.read(hostProvider);
    final Settings settings = state.settings;
    final List<Entry> files = state.files.toList();
    int total = state.results.fold(0, (sum, item) => sum + item.product!.bytes.length);
    for (int i = 0; i < files.length; i++) {
      final Entry entry = files[i];
      if (entry.product != null) {
        continue;
      }
      state = Batch(settings: settings, files: List.unmodifiable(files), working: i);
      Problem? problem;
      Product? product;
      try {
        if (entry.source.size > maxInputBytes) throw Problem.limit;
        final Product result = await host.convert(entry.source, settings);
        if (total + result.bytes.length > maxOutputBytes) throw Problem.output;
        total += result.bytes.length;
        product = result;
      } on Problem catch (issue) {
        problem = issue;
      } on Object catch (error) {
        log('Could not convert file (${error.runtimeType}).', name: 'convert');
        problem = Problem.unsupported;
      }
      if (!ref.mounted) return;
      files[i] = (source: entry.source, name: entry.name, product: product, problem: problem);
      if (state.stopping) break;
    }
    state = Batch(settings: settings, files: List.unmodifiable(files));
  }

  /// Sends only a file chosen for editing, after an explicit button press.
  Future<void> edit(SourceFile file) async {
    final Future<bool> Function()? action = file.edit;
    if (action == null || state.working != null) return;
    bool opened = false;
    try {
      opened = await action();
    } on Object catch (error) {
      log('Editor handoff failed (${error.runtimeType}).', name: 'convert');
    }
    if (!opened && ref.mounted && state.files.any((entry) => entry.source == file) && state.working == null) {
      state = Batch(settings: state.settings, files: state.files, warning: Problem.edit);
    }
  }

  /// Offers either the single output or all successful files in a ZIP.
  Future<void> download() async {
    if (state.working != null) return;
    final ConversionHost host = ref.read(hostProvider);
    final List<Entry> results = state.results;
    if (results.isEmpty) return;
    if (results.length == 1) {
      host.download(results.single.name, results.single.product!.bytes);
      return;
    }
    final Batch before = state;
    state = Batch(settings: before.settings, files: before.files, working: before.files.length);
    try {
      final Uint8List bytes = await host.archive(results);
      if (!ref.mounted) return;
      host.download('Focale Convert.zip', bytes);
      state = before;
    } on Object {
      if (ref.mounted) state = Batch(settings: before.settings, files: before.files, warning: Problem.archive);
    }
  }
}
