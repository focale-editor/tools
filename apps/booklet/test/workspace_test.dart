import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/workspace.dart';
import 'package:focale_tools/files.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, GlobalMaterialLocalizations;
import 'package:slang_flutter/slang_flutter.dart' show ExtAppLocale, ExtAppLocaleUtils;

/// Keeps the preview fallback and controls testable independently of PDF.js.
class _Host implements Host {
  @override
  void display(bool visible) {}
  @override
  void close() {}
  @override
  void choose() {}
  @override
  void discard(int id) {}
  @override
  Future<Uint8List> thumbnails(int id, int start) async => throw const FormatException();
  @override
  void fit(int minimumHeight) {}
  @override
  Future<DocumentInfo> open(int id, Uint8List bytes) async => (pages: 17, annotations: true);
  @override
  Future<Uint8List> preview(Job job, int index) async => throw const FormatException();
  @override
  Future<void> save(String name, Job job, Output output) async {}
}

void main() {
  for (final (AppLocale locale, double width) in [
    for (final AppLocale language in AppLocale.values) (language, 292.0),
    (AppLocale.fr, 1086.0),
  ]) {
    testWidgets('${locale.languageTag} duplex, padding and proof at $width', (tester) async {
      LocaleSettings.setLocaleSync(locale);
      await tester.binding.setSurfaceSize(Size(width, width > 700 ? 624 : 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(overrides: [hostProvider.overrideWithValue(_Host())]);
      addTearDown(container.dispose);
      await container.read(sourceProvider.notifier).add([
        SourceFile(name: 'notes.pdf', size: 10, read: () async => Uint8List(10)),
      ]);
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
      expect(find.text(t.booklet.sheet(n: 1, total: 5)), findsOneWidget);
      expect(find.text(t.booklet.blank), findsOneWidget);
      expect(find.text(t.booklet.previewError), findsOneWidget);
      expect(find.text(t.booklet.annotations), findsOneWidget);
      await tester.tap(find.text(t.booklet.back));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
      final SettingsController settings = container.read(settingsProvider.notifier);
      settings.update(manual: true, layout: const Layout(paper: .custom, signature: 2));
      await tester.pumpAndSettle();
      expect(find.text('1 · ${t.booklet.front}'), findsOneWidget);
      await tester.tap(find.text(t.booklet.proof));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.sheet(n: 1, total: 1)), findsOneWidget);
      expect(find.text(t.booklet.annotations), findsNothing);
      expect(find.text(t.booklet.resume), findsOneWidget);
      await tester.tap(find.text(t.booklet.resume));
      await tester.pumpAndSettle();
      settings.update(manual: false, layout: const Layout(signature: 2), view: ViewMode.pages);
      await tester.pumpAndSettle();
      await container.read(sourceProvider.notifier).add([
        SourceFile(name: 'notes.pdf', size: 2, read: () async => Uint8List(2)),
      ]);
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.range), findsOneWidget);
      expect(find.text('1–4 / 17').hitTestable(), findsOneWidget);
      expect(find.text(t.booklet.file(n: 1, total: 2)), findsOneWidget);
      await tester.tap(find.text(t.booklet.read));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.spread(n: 1, total: 19)), findsOneWidget);
      await tester.ensureVisible(find.text(t.booklet.advanced));
      await tester.tap(find.text(t.booklet.advanced));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.scale), findsOneWidget);
      await tester.ensureVisible(find.text(t.booklet.binding));
      await tester.tap(find.text(t.booklet.binding));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.holes), findsOneWidget);
      expect(find.text(t.booklet.scale), findsNothing);
      await tester.ensureVisible(find.text(t.booklet.mode));
      await tester.tap(find.text(t.booklet.mode));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.split), findsOneWidget);
      await tester.ensureVisible(find.text(t.booklet.reset));
      await tester.tap(find.text(t.booklet.reset));
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.advanced), findsOneWidget);
      expect(container.read(settingsProvider).layout.signature, 0);
      container.read(sourceProvider.notifier).lose();
      await tester.pumpAndSettle();
      expect(find.text(t.booklet.lost), findsOneWidget);
    });
  }
}
