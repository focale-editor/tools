import 'dart:convert';
import 'dart:io';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

import '../tool/pages.dart';

void main() {
  final Map<String, String> pages = renderPages(
    editorOrigin: 'https://editor.example',
    siteOrigin: 'https://convert.example',
  );

  test('every Slang locale has a home and matching links to the same conversion', () {
    final Set<String> slugs = {'', 'notices', ...AppLocaleUtils.instance.baseLocale.translations.site.guides.keys};
    expect(pages, hasLength(AppLocale.values.length * slugs.length));
    for (final AppLocale locale in AppLocale.values) {
      final String root = locale == AppLocaleUtils.instance.baseLocale ? '/' : '/${locale.languageTag}/';
      for (final String slug in slugs) {
        final String path = slug.isEmpty ? root : '$root$slug/';
        final Document document = parse(pages[path]!);
        final String target = slug.isEmpty || slug == 'notices' ? '' : parseGuide(slug).target.name;
        expect(document.documentElement!.attributes['lang'], locale.languageTag);
        expect(document.documentElement!.attributes['data-format'], target);
        expect(document.outerHtml, isNot(contains('[[')));
        expect(document.querySelector('.open')!.attributes['href'], 'https://editor.example/');
        expect(document.querySelector('.languages [aria-current]')!.attributes['lang'], locale.languageTag);
        for (final AppLocale other in AppLocale.values) {
          final String otherRoot = other == AppLocaleUtils.instance.baseLocale ? '/' : '/${other.languageTag}/';
          final String alternate = slug.isEmpty ? otherRoot : '$otherRoot$slug/';
          final String language = '[hreflang="${other.languageTag}"]';
          expect(document.querySelector('link$language')!.attributes['href'], 'https://convert.example$alternate');
          if (other != locale) expect(document.querySelector('a$language')!.attributes['href'], alternate);
        }
        if (slug == 'notices') {
          expect(document.querySelector('h1')!.text, locale.translations.site.labels['licenses']);
          expect(document.querySelector('[download]'), isNull);
          final Element repository = document.querySelector('.intro .primary-action')!;
          expect(repository.text.trim(), 'Github');
          expect(repository.attributes['href'], 'https://github.com/focale-editor/convert');
          const String files = 'https://github.com/focale-editor/convert/blob/main';
          expect(document.querySelector('a[rel="license"]')!.attributes['href'], '$files/LICENSE');
          for (final String path in [
            'lib/shared/LICENSE',
            'web/notices/inter.txt',
            'web/notices/space-grotesk.txt',
            'web/notices/noto-cjk.txt',
            'web/notices/noto-sans.txt',
          ]) {
            expect(document.querySelector('a[href="$files/$path"]'), isNotNull);
            expect(File(path).existsSync(), isTrue);
          }
          const String theme = 'https://github.com/focale-editor/website/blob/main/packages/focale-web-theme/LICENSE';
          expect(document.querySelector('a[href="$theme"]'), isNotNull);
          expect(document.querySelector('a[href="notices/flutter.txt"]'), isNotNull);
          expect(document.querySelector('.codec-panel a[href*="/archive/"]'), isNull);
          expect(document.querySelector('.codec-panel a[href="notices/codecs.txt"]'), isNotNull);
          expect(document.querySelector('script[src="start.js"]'), isNull);
          expect(document.querySelector('footer a:last-child')!.attributes['href'], root);
          continue;
        }
        expect(document.querySelector('#pick')!.text.trim(), locale.translations.site.labels['select']);
        expect(document.querySelector('footer a:last-child')!.attributes['href'], '${root}notices/');
        final List<Element> shortcuts = document.querySelectorAll('.routes a');
        expect(shortcuts, hasLength(slugs.length - (slug.isEmpty ? 2 : 3)));
        for (final Element shortcut in shortcuts) {
          final String href = shortcut.attributes['href']!;
          expect(pages, contains(href));
          expect(href, isNot(path));
          expect(parse(pages[href]!).documentElement!.attributes['lang'], locale.languageTag);
        }
      }
    }
  });

  test('a GitHub project path prefixes internal URLs only', () {
    final Map<String, String> site = renderPages(
      editorOrigin: 'https://editor.example',
      siteOrigin: 'https://convert.example',
      basePath: '/convert',
    );
    final Document document = parse(site['/fr/notices/']!);
    expect(document.querySelector('base')!.attributes['href'], '/convert/');
    expect(document.querySelector('.brand')!.attributes['href'], '/convert/fr/');
    expect(
      document.querySelector('link[hreflang="x-default"]')!.attributes['href'],
      'https://convert.example/convert/notices/',
    );
    expect(document.querySelector('a[hreflang="zh-Hant"]')!.attributes['href'], '/convert/zh-Hant/notices/');
    expect(document.querySelector('footer a')!.attributes['href'], 'https://focale-editor.app/fr/');
    expect(document.querySelector('.open')!.attributes['href'], 'https://editor.example/');
  });

  test('all source catalogs contain the same nonempty keys and parameters without fallback', () {
    for (final String file in ['converter', 'site']) {
      Map<String, dynamic> read(String locale) =>
          jsonDecode(File('lib/i18n/$locale/$file.i18n.json').readAsStringSync()) as Map<String, dynamic>;
      final Map<String, dynamic> base = read('en');
      for (final AppLocale locale in AppLocale.values) {
        _compare(base, read(locale.languageTag), '${locale.languageTag}/$file');
      }
    }
  });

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
    for (final String slug in ['png-to-png', 'xyz-to-jpg', 'jpg-to-psd', '../heic-to-jpg', 'png-to-svg/..']) {
      expect(() => parseGuide(slug), throwsFormatException);
    }
  });
}

/// Checks source keys directly because Slang can fill missing translations.
void _compare(Map<String, dynamic> base, Map<String, dynamic> translation, String path) {
  expect(translation.keys.toSet(), base.keys.toSet(), reason: path);
  for (final String key in base.keys) {
    final Object? value = translation[key];
    final String name = '$path/$key';
    if (value is Map<String, dynamic>) {
      _compare(base[key] as Map<String, dynamic>, value, name);
    } else {
      expect((value as String).trim(), isNotEmpty, reason: name);
      final RegExp parameter = RegExp(r'\{\w+\}');
      expect(
        parameter.allMatches(value).map((m) => m[0]),
        unorderedEquals(parameter.allMatches(base[key] as String).map((m) => m[0])),
        reason: name,
      );
    }
  }
}
