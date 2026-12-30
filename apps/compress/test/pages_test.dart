import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_site/site.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

import '../../../tool/site_tests.dart';
import '../tool/pages.dart';

void main() {
  checkPages(
    renderPages: renderPages,
    languages: [for (final AppLocale locale in AppLocale.values) locale.languageTag],
    tool: 'compress',
    preset: 'format',
    presets: {for (final String slug in AppLocale.en.translations.site.guides.keys) slug: slug},
    selectLabel: (tag) => siteLabels(tag).images['select']!,
  );

  test('the picker only accepts the supported formats', () {
    final Map<String, String> pages = renderPages(
      editorOrigin: 'https://editor.example',
      siteOrigin: 'https://compress.example',
    );
    expect(parse(pages['/fr/']!).querySelector('#input')!.attributes['accept'], '.jpg,.jpeg,.png,.webp,.avif');
  });
}
