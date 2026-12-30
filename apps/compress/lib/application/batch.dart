import 'dart:async';
import 'dart:developer';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_raster/codec.dart';
import 'package:focale_raster/limits.dart';
import 'package:focale_tools/files.dart';

/// Browser operations kept out of the controller for deterministic tests.
abstract interface class Host {
  /// Opens the system picker.
  void choose();

  /// Toggles the drop zone and workspace.
  void display(bool visible);

  /// Processes one file. Check for superseded work before starting another trial.
  Future<Result> process(SourceFile file, Options options, void Function() check);

  /// Releases an interrupted codec.
  void cancel();

  /// Packages the requested names and bytes off the main thread.
  Future<Uint8List> archive(Map<String, Uint8List> files);

  /// Saves the selected result.
  void download(String name, Uint8List bytes);
}

/// Provided at startup.
final hostProvider = Provider<Host>((ref) => throw StateError('Missing browser host'));

/// Single user selection and its current results.
final batchProvider = NotifierProvider<BatchController, Batch>(BatchController.new);

/// Keep the detected input format while a new preview is pending.
typedef Entry = ({SourceFile source, StillFormat? input, Result? result, Problem? problem});

/// Immutable view of a batch, with one active comparison at a time.
class Batch {
  /// Original order determines both the display and the ZIP order.
  final List<Entry> files;

  /// Source selected in the comparison.
  final int selected;

  /// Parameters shared by all files.
  final Options options;

  /// Whether a new preview or export is still pending.
  final bool busy;

  /// Whether saving a ZIP is in progress.
  final bool packing;

  /// Batch-wide error, independent of file errors.
  final Problem? warning;

  /// Creates a batch revision.
  const Batch({
    this.files = const [],
    this.selected = 0,
    this.options = defaults,
    this.busy = false,
    this.packing = false,
    this.warning,
  });

  /// Successful results only.
  Iterable<Entry> get ready => files.where((item) => item.result != null);

  /// Current comparison or error entry.
  Entry get active => files[selected];

  /// An empty target field never silently becomes a quality-based export.
  bool get valid => options.targetKib != 0;
}

/// Owns the serial queue and cancels outdated previews when settings change.
final class BatchController extends Notifier<Batch> {
  /// Revision captured by the worker and ZIP callbacks.
  int _revision = 0;

  /// Short delay allows continuous slider and text edits.
  Timer? _timer;

  /// True only while a codec operation might need interruption.
  bool _running = false;

  @override
  Batch build() {
    ref.onDispose(() {
      _timer?.cancel();
      _revision++;
    });
    return const Batch();
  }

  /// Queues new inputs without recomputing previous completed results.
  void add(List<SourceFile> files) {
    if (files.isEmpty || state.packing) return;
    final int available = maxFiles - state.files.length;
    final List<Entry> next = [
      ...state.files,
      for (final file in files.take(available))
        (source: file, input: null, result: null, problem: file.size > maxInputBytes ? Problem.limit : null),
    ];
    ref.read(hostProvider).display(true);
    _schedule(next, state.selected, state.options, warning: files.length > available ? Problem.limit : null);
  }

  /// Brings a different result into view without changing export settings.
  void select(int index) {
    state = Batch(
      files: state.files,
      selected: index,
      options: state.options,
      busy: state.busy,
      packing: state.packing,
      warning: state.warning,
    );
  }

  /// Removes the selected file or clears the entire tool.
  void remove({bool all = false}) {
    if (state.packing) return;
    final List<Entry> next = all ? [] : ([...state.files]..removeAt(state.selected));
    if (next.isEmpty) ref.read(hostProvider).display(false);
    _schedule(
      next,
      next.isEmpty ? 0 : state.selected.clamp(0, next.length - 1),
      next.isEmpty ? defaults : state.options,
    );
  }

  /// Invalidates downloads immediately, retaining no obsolete output bytes.
  void configure(Options options) {
    if (state.options == options || state.packing) return;
    _schedule(
      [
        for (final file in state.files)
          (
            source: file.source,
            input: file.input,
            result: null,
            problem: file.problem == Problem.limit ? Problem.limit : null,
          ),
      ],
      state.selected,
      options,
      delay: const Duration(milliseconds: 320),
    );
  }

  /// Starts one revision; the selected comparison always takes priority.
  void _schedule(List<Entry> files, int selected, Options options, {Problem? warning, Duration delay = Duration.zero}) {
    final int id = ++_revision;
    _timer?.cancel();
    if (_running) ref.read(hostProvider).cancel();
    _running = false;
    final bool busy = options.targetKib != 0 && files.any((entry) => entry.problem == null && entry.result == null);
    state = Batch(files: files, selected: selected, options: options, busy: busy, warning: warning);
    if (busy) _timer = Timer(delay, () => _run(id));
  }

  /// Stops a batch while keeping any complete downloads.
  void cancel() {
    _revision++;
    _timer?.cancel();
    if (_running) ref.read(hostProvider).cancel();
    _running = false;
    state = Batch(files: state.files, selected: state.selected, options: state.options);
  }

  /// Retries unfinished files after manual cancellation.
  void resume() => _schedule(state.files, state.selected, state.options);

  /// Writes only results from the latest request.
  Future<void> _run(int id) async {
    void check() {
      if (id != _revision) throw StateError('Superseded');
    }

    final Host host = ref.read(hostProvider);
    final Options options = state.options;
    final List<int> order = [
      state.selected,
      for (int i = 0; i < state.files.length; i++)
        if (i != state.selected) i,
    ];
    int total = state.ready.fold(0, (sum, item) => sum + item.result!.output.bytes.length);
    for (final int i in order) {
      final Entry file = state.files[i];
      if (file.problem != null || file.result != null) continue;
      Result? result;
      Problem? problem;
      _running = true;
      try {
        result = await host.process(file.source, options, check);
        check();
        if (result.output.bytes.length > maxOutputBytes - total) {
          result = null;
          problem = Problem.outputLimit;
        } else {
          total += result.output.bytes.length;
        }
      } on Problem catch (issue) {
        problem = issue;
      } on Object catch (error) {
        if (id != _revision) return;
        log('Could not compress image (${error.runtimeType}).', name: 'compress');
        problem = Problem.unsupported;
      }
      if (id != _revision) return;
      _running = false;
      final List<Entry> files = [...state.files];
      files[i] = (
        source: file.source,
        input: options.format == null ? result?.format ?? file.input : file.input,
        result: result,
        problem: problem,
      );
      state = Batch(files: files, selected: state.selected, options: options, busy: true, warning: state.warning);
    }
    state = Batch(files: state.files, selected: state.selected, options: options, warning: state.warning);
  }

  /// Downloads a single output or a batch of uniquely named successful files.
  Future<void> save({bool selectedOnly = false}) async {
    final Batch batch = state;
    if (batch.packing || batch.busy || !batch.valid) return;
    final Set<String> names = {};
    final Map<String, Uint8List> files = {};
    for (final entry in batch.ready) {
      final Result result = entry.result!;
      final String name = outputName(entry.source.name, result.format.name, names);
      if (!selectedOnly || entry.source == batch.active.source) files[name] = result.output.bytes;
    }
    if (files.isEmpty) return;
    final Host host = ref.read(hostProvider);
    if (files.length == 1) {
      host.download(files.keys.single, files.values.single);
      return;
    }
    state = Batch(files: batch.files, selected: batch.selected, options: batch.options, packing: true);
    try {
      final Uint8List bytes = await host.archive(files);
      if (!ref.mounted) return;
      host.download('Focale Compress.zip', bytes);
      state = batch;
    } on Object {
      if (ref.mounted) {
        state = Batch(files: batch.files, selected: batch.selected, options: batch.options, warning: Problem.archive);
      }
    }
  }
}
