import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_convert/application/batch.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:test/test.dart';

/// Builds a lazy file for queue tests.
SourceFile _file(String name, {int size = 1}) => SourceFile(name: name, size: size, read: () async => Uint8List(1));

/// Supplies delayed or failed results without accessing real files.
final class _Host implements ConversionHost {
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
  void display(bool active) {}
  @override
  void choose() {}
  @override
  Future<Uint8List> archive(List<Entry> files) async {
    operations.add('zip ${files.length}');
    return Uint8List(2);
  }

  @override
  void download(String name, Uint8List bytes) => operations.add(name);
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
  test('stops between images and resumes without converting the first twice', () async {
    host.gate = Completer();
    controller.add([_file('one'), _file('two')]);
    final Future<void> run = controller.run();
    controller.stop();
    controller.configure(quality: 20);
    controller.remove();
    host.gate!.complete();
    await run;
    expect(container.read(batchProvider).settings.quality, 85);
    expect(host.operations, ['one']);
    await controller.run();
    expect(host.operations, ['one', 'two']);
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
