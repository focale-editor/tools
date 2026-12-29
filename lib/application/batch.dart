import 'dart:developer';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/portable.dart';

/// A browser file whose bytes are loaded on demand and released after use.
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

  /// Immediate settings while the browser is still inspecting the original.
  Set<SourceFeature> get suggestedFeatures => {
    if (RegExp(r'\.svgz?$', caseSensitive: false).hasMatch(name)) SourceFeature.vector,
  };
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
typedef Entry = ({SourceFile source, String name, Product? product, Problem? problem, Set<SourceFeature> features});

/// The preview budget is independent of the file conversion limit.
const int maxPreviewBytes = 8 * 1024 * 1024;

/// Source restrictions that persist across changes to the output settings.
extension EntryAvailability on Entry {
  /// Whether Photoshop only stored a placeholder for the layer stack.
  bool get lacksComposite => features.contains(SourceFeature.missingComposite);

  /// Conversion failures may be retried, but source restrictions are final.
  bool get canAttempt => !lacksComposite && problem != Problem.limit;

  /// Preview the converted file once available, including for large originals.
  bool get exceedsPreviewLimit => _tooLargeForPreview(source, product);
}

/// Applies the same size check to the decoder and the explanation in the UI.
bool _tooLargeForPreview(SourceFile source, Product? product) =>
    (product?.bytes.length ?? source.size) > maxPreviewBytes;

/// Optional bounded previews supplied by a capable host.
abstract interface class PreviewHost {
  /// Returns a PNG preview of the source or its encoded result.
  Future<Uint8List> preview(SourceFile source, Product? product);
}

/// A settings change can reuse the original preview until new bytes are ready.
/// Failures are final because decoding the same bytes again cannot succeed.
final previewProvider = FutureProvider.autoDispose.family<Uint8List?, (SourceFile, Product?)>((ref, request) async {
  final ConversionHost host = ref.watch(hostProvider);
  if (host is! PreviewHost) return null;
  final (SourceFile source, Product? product) = request;
  if (_tooLargeForPreview(source, product)) return null;
  return (host as PreviewHost).preview(source, product);
}, retry: (_, _) => null);

/// Host operations separated from the queue for headless tests.
abstract interface class ConversionHost {
  /// Converts one input into a flat picture or a vector document.
  Future<Product> convert(SourceFile source, Settings settings);

  /// Aborts the current conversion, whose future must then fail promptly.
  void cancel();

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

  /// Optional problem affecting the whole batch.
  final Problem? warning;

  /// Captures a queue revision.
  const Batch({required this.settings, this.files = const [], this.working, this.warning});

  /// Originals that can still contribute to the output.
  Iterable<Entry> get convertible => files.where((entry) => entry.problem == null && !entry.lacksComposite);

  /// Only completed items are offered for download.
  List<Entry> get results => files.where((file) => file.product != null).toList();
}

/// Keeps names unique across different sources and safe in a ZIP.
List<Entry> _queue(
  Iterable<SourceFile> files,
  OutputFormat format, {
  List<Entry> existing = const [],
  Map<SourceFile, Set<SourceFeature>> inspected = const {},
}) {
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
          features: inspected[source] ?? source.suggestedFeatures,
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
  /// Whether the user interrupted the current run.
  bool _cancelled = false;

  @override
  Batch build() => Batch(settings: (format: ref.watch(defaultFormatProvider), quality: 85, threshold: 128));

  /// Adds sources without reading their content. Rejects oversized batches visibly.
  ///
  /// Files added during a run join the end of that run.
  void add(List<SourceFile> files) {
    if (files.isEmpty) return;
    final int count = state.files.length + files.length;
    final bool packing = state.working == state.files.length;
    final List<Entry> next = [
      ...state.files,
      ..._queue(files.take(20 - state.files.length), state.settings.format, existing: state.files),
    ];
    state = Batch(
      settings: state.settings,
      files: next,
      working: packing ? next.length : state.working,
      warning: count > 20 ? Problem.limit : null,
    );
    ref.read(hostProvider).display(true);
  }

  /// Stops queued inspections for discarded or rejected inputs.
  bool contains(SourceFile source) => ref.mounted && state.files.any((entry) => entry.source == source);

  /// Replaces extension hints with header facts while keeping decoded alpha.
  void inspected(SourceFile source, Set<SourceFeature> features) => _updateFeatures(
    source,
    (previous) => {...features, if (previous.contains(SourceFeature.transparency)) SourceFeature.transparency},
  );

  /// Records a transparent pixel found during preview or conversion.
  void foundTransparency(SourceFile source) =>
      _updateFeatures(source, (previous) => {...previous, SourceFeature.transparency});

  /// Applies asynchronous findings to the original, even across format changes.
  void _updateFeatures(SourceFile source, Set<SourceFeature> Function(Set<SourceFeature>) update) {
    if (!ref.mounted) return;
    final int index = state.files.indexWhere((entry) => entry.source == source);
    if (index < 0) return;
    final Entry entry = state.files[index];
    final Set<SourceFeature> next = update(entry.features);
    if (entry.features.length == next.length && entry.features.containsAll(next)) return;
    final List<Entry> files = state.files.toList();
    files[index] = (source: source, name: entry.name, problem: entry.problem, product: entry.product, features: next);
    state = Batch(settings: state.settings, files: files, working: state.working, warning: state.warning);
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
    state = Batch(
      settings: next,
      files: _queue(
        state.files.map((entry) => entry.source),
        next.format,
        inspected: {for (final entry in state.files) entry.source: entry.features},
      ),
    );
  }

  /// Aborts the current file without losing previous results.
  ///
  /// The file stays in the queue, ready for another run.
  void cancel() {
    final int? working = state.working;
    if (working == null || working == state.files.length || _cancelled) return;
    _cancelled = true;
    ref.read(hostProvider).cancel();
  }

  /// Runs one conversion at a time and isolates failures to the affected item.
  Future<void> run() async {
    if (state.working != null) return;
    final ConversionHost host = ref.read(hostProvider);
    final Settings settings = state.settings;
    int total = state.results.fold(0, (sum, item) => sum + item.product!.bytes.length);
    Problem? warning;
    _cancelled = false;
    // Read the current list on each turn because files can be added meanwhile.
    for (int i = 0; i < state.files.length; i++) {
      final Entry entry = state.files[i];
      if (entry.product != null || !entry.canAttempt) {
        continue;
      }
      state = Batch(settings: settings, files: state.files, working: i, warning: warning);
      Problem? problem;
      Product? product;
      try {
        final Product result = await host.convert(entry.source, settings);
        if (total + result.bytes.length > maxOutputBytes) throw Problem.output;
        total += result.bytes.length;
        product = result;
      } on Problem catch (issue) {
        if (!_cancelled) problem = issue;
      } on Object catch (error) {
        if (!_cancelled) {
          log('Could not convert file (${error.runtimeType}).', name: 'convert');
          problem = Problem.unsupported;
        }
      }
      if (!ref.mounted) return;
      warning = state.warning;
      final List<Entry> files = state.files.toList();
      files[i] = (
        source: entry.source,
        name: entry.name,
        product: product,
        problem: problem,
        features: files[i].features,
      );
      state = Batch(settings: settings, files: files, working: i, warning: warning);
      if (_cancelled) break;
    }
    state = Batch(settings: settings, files: state.files, warning: warning);
    // The preview shares the codec worker and may have been interrupted too.
    if (_cancelled) ref.invalidate(previewProvider);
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
      state = Batch(settings: before.settings, files: state.files, warning: state.warning);
    } on Object {
      if (ref.mounted) state = Batch(settings: before.settings, files: state.files, warning: Problem.archive);
    }
  }
}
