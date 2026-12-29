import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_convert/application/batch.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:test/test.dart';

/// Builds a lazy file for queue tests.
SourceFile _file(String name, {int size = 1}) => SourceFile(name: name, size: size, read: () async => Uint8List(1));

/// Supplies delayed or failed results without accessing real files.
base class _Host implements ConversionHost {
  /// Recorded calls, in processing order.
  final List<String> operations = [];

  /// Optional gate used to exercise cancellation.
  Completer<void>? gate;

  @override
  Future<Product> convert(SourceFile source, Settings settings) async {
    operations.add(source.name);
    await gate?.future;
    if (source.name == 'bad') throw const FormatException();
    return (bytes: Uint8List(10), width: 5, height: 7);
  }

  @override
  void cancel() => gate!.completeError(StateError('Cancelled'));
  @override
  void display(bool active) {}
  @override
  void choose() {}
  @override
  Future<Uint8List> archive(List<Entry> files) async {
    operations.add('zip ${files.length}');
    await gate?.future;
    return Uint8List(2);
  }

  @override
  void download(String name, Uint8List bytes) => operations.add(name);
}

/// Counts previews of a file that can never be decoded.
final class _BrokenPreviewHost extends _Host implements PreviewHost {
  /// Number of decoding attempts.
  int attempts = 0;

  @override
  Future<Uint8List> preview(SourceFile source, Product? product) async {
    attempts++;
    throw const FormatException();
  }
}

void main() {
  late _Host host;
  late ProviderContainer container;
  late BatchController controller;
  setUp(() {
    host = _Host();
    container = ProviderContainer(overrides: [hostProvider.overrideWithValue(host)]);
    controller = container.read(batchProvider.notifier);
    addTearDown(container.dispose);
  });

  test('resolves case-insensitive collisions and strips folder components', () async {
    controller.add([_file('../Folder/Photo.png'), _file('photo.jpeg'), _file('bad')]);
    await controller.run();
    final Batch batch = container.read(batchProvider);
    expect(batch.results.map((entry) => entry.name), ['Photo.webp', 'photo (2).webp']);
    expect(batch.files.last.problem, Problem.unsupported);
    await controller.download();
    expect(host.operations.last, 'Focale Convert.zip');
    expect(host.operations, contains('zip 2'));
    controller.configure(format: OutputFormat.png);
    expect(container.read(batchProvider).results, isEmpty);
    expect(container.read(batchProvider).files.first.name, 'Photo.png');
  });
  test('preserves completed downloads and reserves their names when appending files', () async {
    controller.add([_file('logo.png')]);
    await controller.run();
    controller.add([_file('logo.svg')]);
    await controller.run();
    expect(host.operations, ['logo.png', 'logo.svg']);
    expect(container.read(batchProvider).results.map((entry) => entry.name), ['logo.webp', 'logo (2).webp']);
  });
  test('cancels the current image and resumes without converting the first twice', () async {
    controller.add([_file('one')]);
    await controller.run();
    controller.add([_file('two'), _file('three')]);
    host.gate = Completer();
    final Future<void> run = controller.run();
    controller.configure(quality: 20);
    controller.remove();
    controller.cancel();
    controller.cancel();
    await run;
    final Batch batch = container.read(batchProvider);
    expect(batch.settings.quality, 85);
    expect(batch.working, isNull);
    expect(batch.results.single.name, 'one.webp');
    expect(batch.files.map((entry) => entry.problem), everyElement(isNull));
    expect(host.operations, ['one', 'two']);
    host.gate = null;
    await controller.run();
    expect(host.operations, ['one', 'two', 'two', 'three']);
    expect(container.read(batchProvider).results, hasLength(3));
  });
  test('converts files added during a run and keeps the limit warning', () async {
    host.gate = Completer();
    controller.add([_file('one')]);
    final Future<void> run = controller.run();
    controller.add([_file('two')]);
    controller.add([for (int i = 0; i < 20; i++) _file('more$i')]);
    host.gate!.complete();
    await run;
    final Batch batch = container.read(batchProvider);
    expect(batch.results, hasLength(20));
    expect(host.operations.take(2), ['one', 'two']);
    expect(batch.warning, Problem.limit);
    expect(batch.working, isNull);
  });
  test('cancelling skips files added during a run', () async {
    host.gate = Completer();
    controller.add([_file('one')]);
    final Future<void> run = controller.run();
    controller.add([_file('two')]);
    controller.cancel();
    await run;
    expect(host.operations, ['one']);
    expect(container.read(batchProvider).files, hasLength(2));
  });
  test('keeps files added while packing', () async {
    controller.add([_file('one'), _file('two')]);
    await controller.run();
    host.gate = Completer();
    final Future<void> download = controller.download();
    controller.add([_file('three')]);
    expect(container.read(batchProvider).working, 3);
    controller.cancel();
    host.gate!.complete();
    await download;
    expect(host.operations, contains('zip 2'));
    expect(container.read(batchProvider).files, hasLength(3));
    expect(container.read(batchProvider).working, isNull);
  });
  test('inspection and alpha survive changes and conversions, even when received out of order', () async {
    final SourceFile source = _file('renamed.svg');
    controller.add([source]);
    controller.foundTransparency(source);
    controller.configure(format: OutputFormat.jpg);
    host.gate = Completer();
    final Future<void> run = controller.run();
    controller.inspected(source, {SourceFeature.animated});
    host.gate!.complete();
    await run;
    final Entry converted = container.read(batchProvider).results.single;
    expect(converted.features, {SourceFeature.animated, SourceFeature.transparency});
    controller.inspected(source, {SourceFeature.metadata});
    expect(container.read(batchProvider).results.single.product, converted.product);
    controller.configure(format: OutputFormat.png);
    expect(container.read(batchProvider).files.single.features, {SourceFeature.metadata, SourceFeature.transparency});
  });

  test('late findings cannot affect a new file with the same name', () {
    final SourceFile removed = _file('photo.png');
    controller.add([removed]);
    controller.remove();
    controller.add([_file(removed.name)]);
    expect(controller.contains(removed), isFalse);
    controller.inspected(removed, {SourceFeature.animated});
    controller.foundTransparency(removed);
    expect(container.read(batchProvider).files.single.features, isEmpty);
  });

  test('an unavailable Photoshop file stays blocked across settings changes and mixed batches', () async {
    final SourceFile placeholder = _file('art.psd');
    controller.add([placeholder]);
    controller.inspected(placeholder, {SourceFeature.photoshop, SourceFeature.missingComposite});
    controller.configure(format: OutputFormat.png);
    expect(container.read(batchProvider).convertible, isEmpty);
    await controller.run();
    expect(host.operations, isEmpty);
    controller.add([_file('photo.jpg')]);
    await controller.run();
    await controller.download();
    expect(host.operations, ['photo.jpg', 'photo.png']);
    expect(container.read(batchProvider).results.single.name, 'photo.png');
  });

  test('the preview limit does not prevent conversion or a smaller result preview', () async {
    final _BrokenPreviewHost previews = _BrokenPreviewHost();
    final ProviderContainer scoped = ProviderContainer(overrides: [hostProvider.overrideWithValue(previews)]);
    addTearDown(scoped.dispose);
    final SourceFile large = _file('large.png', size: maxPreviewBytes + 1);
    final BatchController queue = scoped.read(batchProvider.notifier);
    queue.add([large]);
    expect(await scoped.read(previewProvider((large, null)).future), isNull);
    expect(previews.attempts, 0);
    await queue.run();
    final Entry converted = scoped.read(batchProvider).results.single;
    expect(converted.exceedsPreviewLimit, isFalse);
    await expectLater(scoped.read(previewProvider((large, converted.product)).future), throwsFormatException);
    expect(previews.attempts, 1);
  });

  test('does not retry a preview that failed', () async {
    final _BrokenPreviewHost broken = _BrokenPreviewHost();
    final ProviderContainer previews = ProviderContainer(overrides: [hostProvider.overrideWithValue(broken)]);
    addTearDown(previews.dispose);
    previews.listen(previewProvider((_file('bad'), null)), (_, _) {}, onError: (_, _) {});
    // The default policy would retry after 200 ms.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(broken.attempts, 1);
  });
  test('does not open oversized sources and surfaces the batch limit', () async {
    controller.add([_file('large', size: maxInputBytes + 1), for (int i = 0; i < 20; i++) _file('small$i')]);
    expect(container.read(batchProvider).warning, Problem.limit);
    await controller.run();
    expect(container.read(batchProvider).files.first.problem, Problem.limit);
    expect(host.operations, hasLength(19));
    controller.remove();
    expect(container.read(batchProvider).files, isEmpty);
  });
}
