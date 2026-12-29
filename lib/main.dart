import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/data/browser_host.dart';
import 'package:focale_booklet/design/theme/app_theme.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/workspace.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, GlobalMaterialLocalizations;
import 'package:slang_flutter/slang_flutter.dart' show ExtAppLocale, ExtAppLocaleUtils;
import 'package:web/web.dart' as web;

/// Connects the static entry page to the embedded Flutter view.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final web.Element root = web.document.documentElement!;
  final String? target = root.getAttribute('data-paper');
  final AppLocale locale = AppLocaleUtils.parse(root.getAttribute('lang') ?? '');
  LocaleSettings.setLocaleSync(locale);
  final web.CSSStyleDeclaration style = web.window.getComputedStyle(root);
  final FThemeData theme = appTheme(
    language: locale.languageTag,
    color: (name) {
      final String hex = style.getPropertyValue('--color-$name').trim().substring(1);
      return Color(int.parse('ff$hex', radix: 16));
    },
  );
  final BrowserHost host = BrowserHost();
  final ProviderContainer container = ProviderContainer(
    overrides: [
      hostProvider.overrideWithValue(host),
      storageProvider.overrideWithValue((load: host.load, save: host.remember)),
      if (target != null && target.isNotEmpty) paperProvider.overrideWithValue(Paper.values.byName(target)),
    ],
  );
  host.listen(container.read(sourceProvider.notifier));
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        title: web.document.title,
        debugShowCheckedModeBanner: false,
        locale: locale.flutterLocale,
        supportedLocales: AppLocaleUtils.instance.supportedLocales,
        localizationsDelegates: const [FLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        builder: (context, child) => FTheme(data: theme, child: child!),
        home: const Workspace(),
      ),
    ),
  );
}
