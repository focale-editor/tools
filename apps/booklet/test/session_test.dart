import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_tools/files.dart';

/// Simulates an eight-page document with a delayable export.
final class _Host implements Host {
  /// Names and settings received by the writer.
  final List<(String, Output, bool)> downloads = [];

  /// Allows a test to keep an export pending.
  Completer<void>? wait;

  /// Number of requests submitted to the PDF worker.
  int opened = 0;

  /// Whether Flutter has replaced the static picker.
  bool visible = false;

  @override
  void display(bool visible) => this.visible = visible;
  @override
  void close() {}
  @override
  void choose() {}
  @override
  void discard(int id) => discarded.add(id);

  /// Worker IDs removed during rollback or removal.
  final List<int> discarded = [];

  @override
  Future<Uint8List> thumbnails(int id, int start) async {
    renders++;
    throw const FormatException();
  }

  /// Number of previews and thumbnails requested, all of which fail.
  int renders = 0;

  @override
  void fit(int minimumHeight) {}
  @override
  Future<DocumentInfo> open(int id, Uint8List bytes) async {
    opened++;
    return (pages: 8, annotations: false);
  }

  @override
  Future<Uint8List> preview(Job job, int index) async {
    renders++;
    throw const FormatException();
  }

  @override
  Future<void> save(String name, Job job, Output output) async {
    downloads.add((name, output, job.proof));
    await wait?.future;
  }
}

void main() {
  late _Host host;
  late ProviderContainer container;
  late SourceController controller;
  setUp(() {
    host = _Host();
    container = ProviderContainer(
      overrides: [hostProvider.overrideWithValue(host), paperProvider.overrideWithValue(Paper.a3)],
    );
    addTearDown(container.dispose);
    controller = container.read(sourceProvider.notifier);
  });

  test('invalid size is rejected before the first byte is read', () async {
    await controller.add([SourceFile(name: 'large.pdf', size: maxBytes + 1, read: () => fail('must not read'))]);
    expect(container.read(sourceProvider)!.failed, isTrue);
    expect(host.opened, 0);
    controller.close();
    expect(host.visible, isFalse);
  });
  test('closing or replacing a pending selection discards stale results', () async {
    final Completer<Uint8List> reader = Completer();
    final Future<void> pending = controller.add([SourceFile(name: 'first.pdf', size: 10, read: () => reader.future)]);
    controller.close();
    await controller.add([SourceFile(name: 'last.pdf', size: 2, read: () async => Uint8List(2))]);
    reader.complete(Uint8List(10));
    await pending;
    expect(container.read(sourceProvider)!.name, 'last.pdf');
    expect(host.opened, 1);
    expect(host.visible, isTrue);
  });
  test('proof resets sheet navigation, manual rotation only affects manual jobs', () async {
    await controller.add([SourceFile(name: 'note.PDF', size: 2, read: () async => Uint8List(2))]);
    final SettingsController prefs = container.read(settingsProvider.notifier);
    final ExportController export = container.read(exportProvider.notifier);
    final Layout paper = container.read(settingsProvider).layout;
    expect(paper.paper, Paper.a3);
    prefs.update(index: 3, manual: true, layout: paper.copyWith(rotate: true, reverse: true));
    prefs.update(proof: true);
    expect(container.read(settingsProvider).index, 0);
    await export.download(.fronts);
    prefs.update(proof: false);
    await export.download(.backs);
    prefs.update(manual: false);
    expect(container.read(settingsProvider).layout.rotate, isFalse);
    expect(container.read(settingsProvider).layout.reverse, isFalse);
    await export.download(.duplex);
    expect(host.downloads, [
      ('Focale-test-1-fronts.pdf', Output.fronts, true),
      ('note-booklet-2-backs.pdf', Output.backs, false),
      ('note-booklet.pdf', Output.duplex, false),
    ]);
  });
  test('duplicate clicks and stale download failures do not affect a replacement', () async {
    await controller.add([SourceFile(name: 'old.pdf', size: 2, read: () async => Uint8List(2))]);
    final ExportController export = container.read(exportProvider.notifier);
    host.wait = Completer();
    final Future<void> job = export.download(.duplex);
    await export.download(.duplex);
    expect(host.downloads, hasLength(1));
    controller.close();
    await controller.add([SourceFile(name: 'replacement.pdf', size: 2, read: () async => Uint8List(2))]);
    host.wait!.completeError(StateError('Closed'));
    await job;
    expect(container.read(exportProvider).hasError, isFalse);
    expect(container.read(exportProvider).isLoading, isFalse);
  });

  test('a failed addition leaves the previous book intact and discards new worker entries', () async {
    final SourceFile pdf = SourceFile(name: 'original.pdf', size: 4, read: () async => Uint8List(4));
    await controller.add([pdf]);
    controller.edit(0, '1-2, +2, 8');
    await controller.add([
      pdf,
      SourceFile(name: 'invalid.pdf', size: 1, read: () async => throw const FormatException()),
    ]);
    final Source source = container.read(sourceProvider)!;
    expect(source.failed, isTrue);
    expect(source.pages, [1, 2, null, null, 8]);
    expect(source.parts, hasLength(1));
    expect(host.discarded, [2]);
    await controller.add(List.filled(20, pdf));
    expect(host.opened, 2);
    expect(container.read(sourceProvider)!.parts, hasLength(1));
  });

  test('a failed preview or thumbnail is reported without rendering again', () async {
    await controller.add([SourceFile(name: 'odd.pdf', size: 2, read: () async => Uint8List(2))]);
    container.listen(previewProvider, (_, _) {});
    container.listen(thumbnailsProvider((1, 0)), (_, _) {});
    // Beyond the preview delay and the first automatic retry.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(container.read(previewProvider), isA<AsyncError<Uint8List?>>());
    expect(container.read(thumbnailsProvider((1, 0))), isA<AsyncError<Uint8List>>());
    expect(host.renders, 2);
  });

  test('losing the worker asks for the files again and ignores pending additions', () async {
    final SourceFile pdf = SourceFile(name: 'original.pdf', size: 4, read: () async => Uint8List(4));
    await controller.add([pdf]);
    final Completer<Uint8List> reader = Completer();
    final Future<void> pending = controller.add([SourceFile(name: 'next.pdf', size: 4, read: () => reader.future)]);
    controller.lose();
    reader.complete(Uint8List(4));
    await pending;
    expect(container.read(sourceProvider)!.lost, isTrue);
    expect(container.read(sourceProvider)!.loading, isFalse);
    expect(container.read(planProvider), isNull);
    await controller.add([pdf]);
    expect(container.read(sourceProvider)!.lost, isFalse);
    expect(container.read(planProvider)!.valid, isTrue);
  });

  test('moving and removing duplicated PDF names retains the selected pages by identity', () async {
    final SourceFile pdf = SourceFile(name: 'same.pdf', size: 4, read: () async => Uint8List(4));
    await controller.add([pdf, pdf]);
    final SettingsController prefs = container.read(settingsProvider.notifier);
    expect(container.read(settingsProvider).view, ViewMode.pages);
    controller.edit(0, '1-2, +2, 8');
    controller.edit(1, '8-');
    expect(container.read(planProvider)!.valid, isFalse);
    controller.edit(1, '8');
    controller.move(1, 0);
    expect(container.read(sourceProvider)!.pages, [8, 1, 2, null, null, 8]);
    prefs.update(layout: const Layout(split: true, signature: 1));
    expect(container.read(planProvider)!.zip, isTrue);
    await container.read(exportProvider.notifier).download(.duplex);
    expect(host.downloads.single.$1, 'same-booklet.zip');
    controller.remove(1);
    expect(host.discarded, [1]);
    expect(container.read(planProvider)!.count, 1);
    expect(container.read(planProvider)!.zip, isFalse);
    controller.remove(0);
    expect(container.read(planProvider), isNull);
  });

  test('settings survive a new book, while proof, navigation and ranges do not', () async {
    Preferences? saved;
    final ProviderContainer local = ProviderContainer(
      overrides: [
        hostProvider.overrideWithValue(host),
        storageProvider.overrideWithValue((load: () => saved, save: (value) => saved = value)),
      ],
    );
    addTearDown(local.dispose);
    final SourceController files = local.read(sourceProvider.notifier);
    final SourceFile pdf = SourceFile(name: 'private.pdf', size: 4, read: () async => Uint8List(4));
    await files.add([pdf]);
    final SettingsController prefs = local.read(settingsProvider.notifier);
    files.edit(0, '1-6, +2');
    const Layout choice = Layout(mode: .four, scale: 92, offsetY: -4, numbered: true, signature: 1, split: true);
    prefs.update(layout: choice, manual: true);
    prefs.update(index: 1, view: ViewMode.reading);
    prefs.update(layout: choice.copyWith(scale: 0));
    expect(saved!.layout.scale, 92);
    prefs.update(layout: choice, proof: true);
    expect(local.read(planProvider)!.layout.numbered, isFalse);
    expect(local.read(planProvider)!.zip, isFalse);
    prefs.update(manual: false);
    prefs.update(proof: false);
    expect(saved!.manual, isFalse);
    files.close();
    await files.add([pdf]);
    final Plan reopened = local.read(planProvider)!;
    expect(reopened.layout.toMap(), choice.toMap());
    expect(reopened.index, 0);
    expect(reopened.settings.view, ViewMode.sheets);
    expect(reopened.source.parts.single.range, isEmpty);
    local.read(settingsProvider.notifier).reset();
    expect(saved, isNull);
    expect(local.read(settingsProvider).layout.toMap(), const Layout().toMap());
  });

  test('only offer balancing when the signature sizes can actually change', () async {
    final SourceFile pdf = SourceFile(name: 'eight.pdf', size: 4, read: () async => Uint8List(4));
    await controller.add([pdf, pdf]);
    final SettingsController prefs = container.read(settingsProvider.notifier);
    prefs.update(layout: const Layout(signature: 2));
    expect(container.read(planProvider)!.canBalance, isFalse);
    prefs.update(layout: const Layout(signature: 3));
    expect(container.read(planProvider)!.canBalance, isTrue);
    prefs.update(layout: const Layout(signature: 3, mode: .zine));
    expect(container.read(planProvider)!.canBalance, isFalse);
  });
}
