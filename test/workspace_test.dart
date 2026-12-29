import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focale_convert/application/batch.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:focale_convert/presentation/workspace.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, GlobalMaterialLocalizations;
import 'package:slang_flutter/slang_flutter.dart' show ExtAppLocale, ExtAppLocaleUtils;

/// Keeps widget tests independent of the browser and the codec worker.
final class _Host implements ConversionHost {
  @override
  Future<Product> convert(SourceFile source, Settings settings) async => (bytes: Uint8List(10), width: 32, height: 48);
  @override
  void cancel() {}
  @override
  void display(bool active) {}
  @override
  void choose() {}
  @override
  Future<Uint8List> archive(List<Entry> files) async => Uint8List(2);
  @override
  void download(String name, Uint8List bytes) {}
}

void main() {
  for (final (AppLocale locale, double width) in [
    for (final AppLocale language in AppLocale.values) (language, 320.0),
    (AppLocale.fr, 390.0),
    (AppLocale.fr, 1086.0),
  ]) {
    testWidgets('${locale.languageTag} format changes and export at $width', (tester) async {
      LocaleSettings.setLocaleSync(locale);
      await tester.binding.setSurfaceSize(Size(width, width > 700 ? 432 : 672));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(overrides: [hostProvider.overrideWithValue(_Host())]);
      addTearDown(container.dispose);
      container.read(batchProvider.notifier).add([
        SourceFile(name: 'Logo.png', size: 225, read: () async => Uint8List(0), edit: () async => true),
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
      expect(find.text(t.converter.quality), findsOneWidget);
      for (final (String name, int limit) in [('ICO', 256), ('ICNS', 1024)]) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        expect(find.text(t.converter.icon(limit: limit)), findsOneWidget);
        expect(find.text(t.converter.quality), findsNothing);
      }
      await tester.tap(find.text('SVG'));
      await tester.pumpAndSettle();
      expect(find.text(t.converter.threshold), findsOneWidget);
      await tester.tap(find.text(t.converter.convert));
      await tester.pumpAndSettle();
      expect(find.text('Logo.svg'), findsOneWidget);
      expect(find.text(t.converter.save), findsOneWidget);
      expect(find.text(t.converter.edit), findsOneWidget);
    });
  }
}
