import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/data/browser_host.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/workspace.dart';
import 'package:focale_tools/browser.dart';
import 'package:slang_flutter/slang_flutter.dart' show ExtAppLocale, ExtAppLocaleUtils;
import 'package:web/web.dart' as web;

/// Connects the static entry page to the embedded Flutter view.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final web.Element root = web.document.documentElement!;
  final String? target = root.getAttribute('data-paper');
  final AppLocale locale = AppLocaleUtils.parse(root.getAttribute('lang') ?? '');
  LocaleSettings.setLocaleSync(locale);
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
      child: toolApp(
        locale: locale.flutterLocale,
        supportedLocales: AppLocaleUtils.instance.supportedLocales,
        home: const Workspace(),
      ),
    ),
  );
}
