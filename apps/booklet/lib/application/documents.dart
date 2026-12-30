import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/domain/selection.dart';

/// Summary returned by the worker without exposing the source to the UI.
typedef DocumentInfo = ({int pages, bool annotations});

/// A local file whose bytes are only read after checking the batch limits.
typedef Picked = ({String name, int size, Future<Uint8List> Function() read});

/// One source in the document pane.
final class Part {
  /// Unique worker key, independent of the file name.
  final int id;

  /// Display name supplied by the browser.
  final String name;

  /// Compressed size in bytes.
  final int size;

  /// Original page count and annotation status.
  final DocumentInfo info;

  /// Selection typed by the user.
  final String range;

  /// Resolved source page numbers, or null while invalid.
  final List<int?>? selection;

  /// Creates an editable document entry without retaining a file handle.
  Part({required this.id, required this.name, required this.size, required this.info, this.range = ''})
    : selection = _resolve(range, info.pages);

  /// Allows incomplete input while the user is editing.
  static List<int?>? _resolve(String range, int count) {
    try {
      return List.unmodifiable(selectPages(range, count));
    } on FormatException {
      return null;
    }
  }

  /// Replaces this part's selection.
  Part select(String value) => Part(id: id, name: name, size: size, info: info, range: value);
}

/// An ordered collection and the current state of the picker.
final class Source {
  /// Files in logical reading order.
  final List<Part> parts;

  /// Whether a batch is being read.
  final bool loading;

  /// Last batch failed. Previously opened parts are retained.
  final bool failed;

  /// The worker stopped and released the open documents.
  final bool lost;

  /// Takes an immutable snapshot of the workspace.
  Source(List<Part> parts, {this.loading = false, this.failed = false, this.lost = false})
    : parts = List.unmodifiable(parts);

  /// The first file determines the download name.
  String get name => parts.first.name;

  /// Ordered, one-based original numbers within their individual PDFs.
  late final List<int?> pages = [for (final Part part in parts) ...?part.selection];

  /// A valid book contains at least one actual page.
  bool get valid =>
      parts.every((part) => part.selection != null) && pages.length <= maxPages && pages.any((p) => p != null);

  /// Number of requested pages and relevant annotation warning.
  DocumentInfo? get info =>
      parts.isEmpty ? null : (pages: pages.length, annotations: parts.any((part) => part.info.annotations));

  /// Only compact references cross the worker boundary after the file read.
  List<Section> get sections => [for (final Part part in parts) (id: part.id, range: part.range)];
}

/// A single print or preview request.
typedef Job = ({Layout layout, List<Section> sections, bool proof, bool manual, bool reading, bool zip});

/// The browser implementation owns all document buffers and downloads.
abstract interface class Host {
  /// Attaches or hides the Flutter workspace.
  void display(bool visible);

  /// Resizes the view to the visible settings.
  void fit(int minimumHeight);

  /// Opens the browser picker.
  void choose();

  /// Releases the open documents and cancels pending requests.
  void close();

  /// Registers a source in the active worker.
  Future<DocumentInfo> open(int id, Uint8List bytes);

  /// Releases one PDF without closing the others.
  void discard(int id);

  /// Renders the chosen side or reading spread.
  Future<Uint8List> preview(Job job, int index);

  /// Renders four source pages, starting at a zero-based offset.
  Future<Uint8List> thumbnails(int id, int start);

  /// Saves the current print pass.
  Future<void> save(String name, Job job, Output output);
}

/// Browser adapter, replaced by a fake when testing.
final hostProvider = Provider<Host>((ref) => throw StateError('Browser host missing.'));

/// State of the active documents.
final sourceProvider = NotifierProvider<SourceController, Source?>(SourceController.new);

/// Owns the lifetime, order and selection of the open PDFs.
class SourceController extends Notifier<Source?> {
  /// Invalidates pending reads when closing a session.
  int _revision = 0;

  /// Never reuse a worker key, even across sessions.
  int _id = 0;

  @override
  Source? build() => null;

  /// Commits a batch atomically, retaining earlier files if one new PDF fails.
  Future<void> add(List<Picked> files) async {
    if (files.isEmpty || state?.loading == true) return;
    final Host host = ref.read(hostProvider);
    final int revision = ++_revision;
    final List<Part> previous = state?.parts ?? [];
    final List<Part> parts = [...previous];
    final List<int> added = [];
    host.display(true);
    state = Source(previous, loading: true);
    try {
      final int total =
          files.fold(0, (sum, file) => sum + file.size) + previous.fold<int>(0, (sum, file) => sum + file.size);
      if (parts.length + files.length > 20 || total > maxBytes || files.any((file) => file.size <= 0)) {
        throw const FormatException('Input limit reached.');
      }
      int pages = previous.fold(0, (sum, file) => sum + file.info.pages);
      for (final Picked file in files) {
        final Uint8List bytes = await file.read();
        if (revision != _revision) return;
        final int id = ++_id;
        final DocumentInfo info = await host.open(id, bytes);
        if (revision != _revision) return;
        added.add(id);
        pages += info.pages;
        if (pages > maxPages) throw const FormatException('Too many pages.');
        parts.add(Part(id: id, name: file.name, size: file.size, info: info));
      }
      state = Source(parts);
    } on Object {
      if (revision != _revision) return;
      if (previous.isEmpty) {
        host.close();
      } else {
        added.forEach(host.discard);
      }
      state = Source(previous, failed: true);
    }
  }

  /// Updates the page range for a single source.
  void edit(int index, String value) {
    final List<Part> parts = [...state!.parts];
    parts[index] = parts[index].select(value);
    state = Source(parts);
  }

  /// Moves a document together with its selection.
  void move(int from, int to) {
    final List<Part> parts = [...state!.parts];
    final Part part = parts.removeAt(from);
    parts.insert(to, part);
    state = Source(parts);
  }

  /// Drops the original bytes once a file is removed.
  void remove(int index) {
    final List<Part> parts = [...state!.parts];
    if (parts.length == 1) return close();
    ref.read(hostProvider).discard(parts.removeAt(index).id);
    state = Source(parts);
  }

  /// Asks for the files again once the worker holding them has stopped.
  ///
  /// The first batch has nothing to lose, and [add] already reports its failure.
  void lose() {
    if (state == null || state!.parts.isEmpty) return;
    _revision++;
    state = Source(const [], lost: true);
  }

  /// Cancels pending work and returns to the static picker.
  void close() {
    _revision++;
    ref.read(hostProvider)
      ..close()
      ..display(false);
    state = null;
  }
}
