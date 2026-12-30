import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focale_compress/application/batch.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_compress/presentation/workspace.dart';
import 'package:focale_tools/files.dart';
import 'package:focale_tools/labels.dart';
import 'package:forui/forui.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:material_ui/material_ui.dart' show MaterialApp, GlobalMaterialLocalizations;
import 'package:slang_flutter/slang_flutter.dart' show ExtAppLocale, ExtAppLocaleUtils;

/// Holds the first job until the test chooses to finish it.
class _Host implements Host {
  final List<String> downloads = [];
  final List<int> qualities = [];
  final List<String> entries = [];
  Completer<void>? wait;
  int cancellations = 0;
  bool visible = false;

  @override
  void display(bool value) => visible = value;
  @override
  void choose() {}
  @override
  void cancel() => cancellations++;
  @override
  void download(String name, Uint8List bytes) => downloads.add(name);
  @override
  Future<Uint8List> archive(Map<String, Uint8List> files) async {
    entries.addAll(files.keys);
    return Uint8List(20);
  }

  @override
  Future<Result> process(SourceFile file, Options options, void Function() check) async {
    qualities.add(options.quality);
    final Completer<void>? gate = wait;
    wait = null;
    if (gate != null) await gate.future;
    check();
    if (file.name == 'bad') throw Problem.unsupported;
    return (
      output: (bytes: await file.read(), width: 300, height: 180, quality: options.quality, colors: null),
      format: options.format ?? (file.name.endsWith('.png') ? .png : .jpg),
      original: false,
      metadata: true,
      highDepth: false,
      transparent: false,
    );
  }
}

void main() {
  final Uint8List data = img.encodePng(img.Image(width: 3, height: 2));
  SourceFile source([String name = 'sunset.jpg']) => SourceFile(name: name, size: 12456, read: () async => data);
  late ProviderContainer container;
  late _Host host;
  late BatchController controller;
  setUp(() {
    host = _Host();
    container = ProviderContainer(overrides: [hostProvider.overrideWithValue(host)]);
    controller = container.read(batchProvider.notifier);
    addTearDown(container.dispose);
  });

  testWidgets('a late result cannot replace the last adjustment', (tester) async {
    final Completer<void> gate = host.wait = Completer();
    controller.add([source()]);
    await tester.pump(Duration.zero);
    for (final value in [36, 40, 52]) {
      controller.configure((quality: value, format: null, pngColors: null, targetKib: null, resize: false));
    }
    await controller.save();
    expect(host.downloads, isEmpty);
    await tester.pump(const Duration(milliseconds: 330));
    gate.complete();
    await tester.pump();
    expect(host.cancellations, 1);
    expect(host.qualities, [82, 52]);
    expect(container.read(batchProvider).active.result!.output.quality, 52);
  });

  testWidgets('successful files have safe unique names when another source fails', (tester) async {
    controller.add([source('../Photo.jpg'), source('photo.jpeg'), source('bad')]);
    await tester.pump(Duration.zero);
    await controller.save();
    expect(host.entries, ['Photo.jpg', 'photo (2).jpg']);
    expect(host.downloads, ['Focale Compress.zip']);
    controller.select(1);
    await controller.save(selectedOnly: true);
    expect(host.downloads.last, 'photo (2).jpg');
    controller.select(2);
    expect(container.read(batchProvider).active.problem, Problem.unsupported);
    controller.remove(all: true);
    expect(host.visible, isFalse);
  });

  testWidgets('oversized inputs are never read and the batch count stays bounded', (tester) async {
    controller.add([
      for (int i = 0; i < 21; i++) SourceFile(name: 'big', size: 650000000, read: () => throw StateError('read')),
    ]);
    await tester.pump(Duration.zero);
    final Batch state = container.read(batchProvider);
    expect(state.files, hasLength(20));
    expect(state.warning, Problem.limit);
    expect(state.busy, isFalse);
    expect(host.qualities, isEmpty);
  });

  testWidgets('cancel and resume operate only on unfinished items', (tester) async {
    controller.add([source()]);
    await tester.pump(Duration.zero);
    controller.add([source('second.jpg')]);
    controller.cancel();
    await tester.pump(Duration.zero);
    expect(container.read(batchProvider).ready, hasLength(1));
    controller.resume();
    await tester.pump(Duration.zero);
    expect(container.read(batchProvider).ready, hasLength(2));
    expect(host.qualities, hasLength(2));
  });

  for (final (AppLocale locale, double width) in [
    for (final lang in AppLocale.values) (lang, 292.0),
    (AppLocale.fr, 1086.0),
  ]) {
    testWidgets('${locale.languageTag} comparison and target controls at $width', (tester) async {
      LocaleSettings.setLocaleSync(locale);
      await tester.binding.setSurfaceSize(Size(width, width > 700 ? 544 : 816));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      controller.add([source(), source('extra-long-local-filename-01.jpeg')]);
      await tester.pump(Duration.zero);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: locale.flutterLocale,
            supportedLocales: AppLocaleUtils.instance.supportedLocales,
            localizationsDelegates: const [FLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            builder: (context, child) => FTheme(data: FTheme.neutral.dark.touch, child: child!),
            home: const Workspace(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(t.images.archive), findsOneWidget);
      await tester.tap(find.text(t.compress.target));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text(t.compress.resize), findsOneWidget);
      expect(container.read(batchProvider).options.targetKib, 200);
      await tester.tap(find.text(t.images.archive));
      await tester.pumpAndSettle();
      expect(host.downloads, ['Focale Compress.zip']);
      expect(find.text(t.compress.palette), findsNothing);

      controller.add([source('logo.png')]);
      await tester.pumpAndSettle();
      expect(find.text(t.compress.palette), findsOneWidget);
      controller.configure((quality: 82, format: null, pngColors: 32, targetKib: null, resize: false));
      await tester.pump();
      // Controls must remain present while the old results are invalidated.
      expect(find.text(t.compress.palette), findsOneWidget);
      expect(find.text(t.images.quality), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text(t.compress.paletteHint), findsOneWidget);
      expect(find.text(t.compress.colors(count: 32)), findsOneWidget);
      controller.configure((quality: 82, format: null, pngColors: 32, targetKib: 10, resize: false));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text(t.compress.colors(count: '≤ 32')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
