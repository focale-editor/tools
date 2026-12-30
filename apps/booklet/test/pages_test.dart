import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

import '../../../tool/site_tests.dart';
import '../tool/pages.dart';

void main() {
  checkPages(
    renderPages: renderPages,
    languages: [for (final AppLocale locale in AppLocale.values) locale.languageTag],
    namespace: 'booklet',
    preset: 'paper',
    presets: {'a3-to-a4': 'a3', 'a4-to-a5': 'a4', 'a5-to-a6': 'a5', 'letter-to-half-letter': 'letter'},
    selectLabel: (tag) => AppLocaleUtils.parse(tag).translations.site.labels['select']!,
    images: false,
    pdf: true,
    raw: false,
  );
  final Map<String, String> pages = renderPages(
    editorOrigin: 'https://editor.example',
    siteOrigin: 'https://booklet.example',
  );

  test('paper and folded dimensions follow each locale', () {
    expect(pages['/fr/a4-to-a5/'], contains('Imprimer un livret A5 sur du papier A4'));
    expect(pages['/letter-to-half-letter/'], contains('Print a Half Letter booklet on Letter paper'));
    expect(parse(pages['/fr/']!).querySelector('#input')!.attributes['accept'], '.pdf,application/pdf');
  });
}
