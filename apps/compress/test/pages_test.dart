import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_site/site.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

import '../../../tool/site_tests.dart';
import '../tool/pages.dart';

void main() {
  checkPages(
    renderPages: renderPages,
    languages: [for (final AppLocale locale in AppLocale.values) locale.languageTag],
    namespace: 'compress',
    preset: 'format',
    presets: {for (final String slug in AppLocale.en.translations.site.guides.keys) slug: slug},
    selectLabel: (tag) => siteLabels(tag).images['select']!,
    images: true,
    pdf: false,
    raw: false,
  );
  test('pages and notices agree across locales under a Pages path', () {
    final Map<String, String> pages = renderPages(
      editorOrigin: 'https://editor.example',
      siteOrigin: 'https://compress.example',
      basePath: '/compress',
    );
    expect(pages, hasLength(6 * AppLocale.values.length));
    for (final entry in pages.entries) {
      final Document page = parse(entry.value);
      expect(page.querySelector('base')!.attributes['href'], '/compress/');
      expect(page.querySelectorAll('link[hreflang]'), hasLength(AppLocale.values.length + 1));
      expect(page.querySelector('.languages [aria-current]')!.attributes['href'], '/compress${entry.key}');
      if (entry.key.endsWith('/notices/')) {
        expect(page.querySelector('.primary-action')!.attributes['href'], 'https://github.com/focale-editor/tools');
        expect(page.querySelector('script[src="start.js"]'), isNull);
        expect(page.querySelector('a[href="notices/codecs.txt"]'), isNotNull);
      } else {
        expect(page.querySelector('#input')!.attributes['accept'], '.jpg,.jpeg,.png,.webp,.avif');
        for (final route in page.querySelectorAll('.routes a')) {
          final String link = route.attributes['href']!.substring('/compress'.length);
          expect(link, isNot(entry.key));
          expect(pages, contains(link));
        }
      }
    }
  });
  test(
    'rejects unsafe deployment prefixes',
    () => expect(() => renderPages(editorOrigin: '', siteOrigin: '', basePath: '/a/b'), throwsFormatException),
  );
}
