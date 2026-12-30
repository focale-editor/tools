import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:focale_site/site.dart';
import 'package:test/test.dart';

import '../../../tool/site_tests.dart';
import '../tool/pages.dart';

void main() {
  checkPages(
    renderPages: renderPages,
    languages: [for (final AppLocale locale in AppLocale.values) locale.languageTag],
    namespace: 'converter',
    preset: 'format',
    presets: {for (final String slug in AppLocale.en.translations.site.guides.keys) slug: parseGuide(slug).target.name},
    selectLabel: (tag) => siteLabels(tag).images['select']!,
    images: true,
    pdf: true,
    raw: true,
  );
  final Map<String, String> pages = renderPages(
    editorOrigin: 'https://editor.example',
    siteOrigin: 'https://convert.example',
  );

  test('the HTML uses the Flutter names, extensions and presets', () {
    expect(pages['/fr/heic-to-jpg/'], contains('Convertir HEIC en JPEG'));
    expect(pages['/png-to-webp/'], contains('Convert PNG to WebP'));
    for (final OutputFormat format in OutputFormat.values) {
      expect(pages['/'], contains(format.shortLabel));
      expect(pages['/'], contains('.${format.name}'));
    }
    expect(pages['/fr/'], contains('.heif'));
    expect(pages['/fr/'], contains('.psb'));
  });

  test('unknown extensions, unsupported outputs and unsafe route keys are rejected', () {
    for (final String slug in ['png-to-png', 'xyz-to-jpg', 'jpg-to-ai', '../heic-to-jpg', 'png-to-svg/..']) {
      expect(() => parseGuide(slug), throwsFormatException);
    }
  });
}
