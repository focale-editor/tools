import 'dart:convert';
import 'dart:io';

import 'package:focale_site/site.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

/// Runs the same navigation, licensing and translation checks against each real renderer.
void checkPages({
  required String tool,
  required PageRenderer renderPages,
  required List<String> languages,
  required String preset,
  required Map<String, String> presets,
  required String Function(String) selectLabel,
  String? namespace,
}) {
  final Set<Component> components = toolComponents(tool);
  final Map<String, String> pages = renderPages(
    editorOrigin: 'https://editor.example',
    siteOrigin: 'https://tools.example',
  );
  test('every locale has matching pages and links for the same preset', () {
    final Set<String> slugs = {'', 'notices', ...presets.keys};
    expect(pages, hasLength(languages.length * slugs.length));
    for (final String locale in languages) {
      final String root = locale == 'en' ? '/' : '/$locale/';
      for (final String slug in slugs) {
        final String path = slug.isEmpty ? root : '$root$slug/';
        final Document document = parse(pages[path]!);
        final String target = presets[slug] ?? '';
        expect(document.documentElement!.attributes['lang'], locale);
        expect(document.documentElement!.attributes['data-$preset'], target);
        expect(document.outerHtml, isNot(contains('[[')));
        expect(document.querySelector('.open')!.attributes['href'], 'https://editor.example/');
        expect(document.querySelector('.languages [aria-current]')!.attributes['lang'], locale);
        for (final String other in languages) {
          final String otherRoot = other == 'en' ? '/' : '/$other/';
          final String alternate = slug.isEmpty ? otherRoot : '$otherRoot$slug/';
          final String language = '[hreflang="$other"]';
          expect(document.querySelector('link$language')!.attributes['href'], 'https://tools.example$alternate');
          if (other != locale) expect(document.querySelector('a$language')!.attributes['href'], alternate);
        }
        if (slug == 'notices') {
          expect(document.querySelector('h1')!.text, siteLabels(locale).common['licenses']);
          expect(document.querySelector('[download]'), isNull);
          final Element repository = document.querySelector('.intro .primary-action')!;
          expect(repository.text.trim(), 'GitHub');
          expect(repository.attributes['href'], 'https://github.com/focale-editor/tools');
          const String files = 'https://github.com/focale-editor/tools/blob/main';
          expect(document.querySelector('a[rel="license"]')!.attributes['href'], '$files/LICENSE');
          for (final String path in [
            'packages/focale_tools/LICENSE',
            'packages/focale_site/web/notices/inter.txt',
            'packages/focale_site/web/notices/space-grotesk.txt',
            'packages/focale_site/web/notices/noto-cjk.txt',
            'packages/focale_site/web/notices/noto-sans.txt',
          ]) {
            expect(document.querySelector('a[href="$files/$path"]'), isNotNull);
            expect(File('../../$path').existsSync(), isTrue);
          }
          const String theme = 'https://github.com/focale-editor/website/blob/main/packages/focale-web-theme/LICENSE';
          expect(document.querySelector('a[href="$theme"]'), isNotNull);
          expect(document.querySelector('a[href="notices/flutter.txt"]'), isNotNull);
          expect(document.querySelector('.codec-panel a[href*="/archive/"]'), isNull);
          expect(
            document.querySelector('.codec-panel a[href="notices/codecs.txt"]'),
            components.contains(Component.images) ? isNotNull : isNull,
          );
          expect(
            document.querySelector('a[href="notices/pdfjs.txt"]'),
            components.contains(Component.pdf) ? isNotNull : isNull,
          );
          expect(
            document.querySelector('a[href="notices/libraw.txt"]'),
            components.contains(Component.raw) ? isNotNull : isNull,
          );
          expect(document.querySelector('script[src="start.js"]'), isNull);
          expect(document.querySelector('footer a:last-child')!.attributes['href'], root);
          continue;
        }
        expect(document.querySelector('#pick')!.text.trim(), selectLabel(locale));
        expect(document.querySelector('footer a:last-child')!.attributes['href'], '${root}notices/');
        final List<Element> shortcuts = document.querySelectorAll('.routes a');
        expect(shortcuts, hasLength(slugs.length - (slug.isEmpty ? 2 : 3)));
        for (final Element shortcut in shortcuts) {
          final String href = shortcut.attributes['href']!;
          expect(pages, contains(href));
          expect(href, isNot(path));
          expect(parse(pages[href]!).documentElement!.attributes['lang'], locale);
        }
      }
    }
  });

  test('only internal URLs include the hosting prefix', () {
    final Map<String, String> site = renderPages(
      editorOrigin: 'https://editor.example',
      siteOrigin: 'https://tools.example',
      basePath: '/demo',
    );
    expect(site.keys, pages.keys);
    for (final MapEntry(key: path, value: html) in site.entries) {
      final Document page = parse(html);
      expect(page.querySelector('base')!.attributes['href'], '/demo/');
      expect(page.querySelectorAll('link[hreflang]'), hasLength(languages.length + 1));
      expect(page.querySelector('.languages [aria-current]')!.attributes['href'], '/demo$path');
      for (final Element route in page.querySelectorAll('.routes a')) {
        expect(pages, contains(route.attributes['href']!.substring('/demo'.length)));
      }
    }
    final Document document = parse(site['/fr/notices/']!);
    expect(document.querySelector('.brand')!.attributes['href'], '/demo/fr/');
    expect(
      document.querySelector('link[hreflang="x-default"]')!.attributes['href'],
      'https://tools.example/demo/notices/',
    );
    expect(document.querySelector('a[hreflang="zh-Hant"]')!.attributes['href'], '/demo/zh-Hant/notices/');
    expect(document.querySelector('footer a')!.attributes['href'], 'https://focale-editor.app/fr/');
    expect(document.querySelector('.open')!.attributes['href'], 'https://editor.example/');
  });

  test('unsafe hosting prefixes are rejected', () {
    expect(() => renderPages(editorOrigin: '', siteOrigin: '', basePath: '/a/b'), throwsFormatException);
  });

  test('all source catalogs contain the same nonempty keys and parameters without fallback', () {
    for (final String file in [
      'lib/i18n/@/${namespace ?? tool}',
      'lib/i18n/@/site',
      '../../packages/focale_site/lib/i18n/@/site',
      '../../packages/focale_tools/lib/i18n/@/images',
    ]) {
      Map<String, dynamic> read(String locale) =>
          jsonDecode(File('${file.replaceAll('@', locale)}.i18n.json').readAsStringSync()) as Map<String, dynamic>;
      final Map<String, dynamic> base = read('en');
      for (final String locale in languages) {
        _compare(base, read(locale), '$locale/$file');
      }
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
