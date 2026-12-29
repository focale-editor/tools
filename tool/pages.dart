import 'dart:io';

import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:mustache_template/mustache_template.dart';

/// A featured conversion, identified by its translation key and public URL.
typedef Guide = ({String slug, String source, OutputFormat target});

/// Only known extensions can become directory names or Flutter presets.
Guide parseGuide(String slug) {
  if (slug.split('-to-') case [final String source, final String target] when inputFormats.containsKey(source)) {
    final OutputFormat? format = OutputFormat.values.asNameMap()[target];
    if (format != null && target != source) {
      return (slug: slug, source: inputFormats[source]!, target: format);
    }
  }
  throw FormatException('Unknown conversion guide: $slug');
}

/// Keeps the default locale at the root and other languages in subdirectories.
String _home(AppLocale locale) => locale == AppLocaleUtils.instance.baseLocale ? '/' : '/${locale.languageTag}/';

/// Renders the landing pages, conversions and notices from one localized shell.
///
/// Search engines require the absolute [siteOrigin] in alternate language links.
Map<String, String> renderPages({required String editorOrigin, required String siteOrigin, String basePath = ''}) {
  if (basePath.isNotEmpty && !RegExp(r'^/[a-zA-Z0-9._-]+$').hasMatch(basePath)) {
    throw FormatException('Expected an empty Pages path or /repository', basePath);
  }
  // Flutter reserves double braces for substitutions made during its web build.
  const String repository = 'https://github.com/focale-editor/convert';
  final Template notices = Template(File('tool/notices.html').readAsStringSync(), delimiters: '[[ ]]');
  final Template template = Template(
    File('web/index.html').readAsStringSync(),
    name: 'web/index.html',
    delimiters: '[[ ]]',
    partialResolver: (name) => name == 'notices' ? notices : null,
  );
  final List<Guide> guides = AppLocaleUtils.instance.baseLocale.translations.site.guides.keys.map(parseGuide).toList();
  final Map<String, String> pages = {};
  for (final AppLocale locale in AppLocale.values) {
    final AppLocalizations messages = locale.translations;
    final Map<String, String> descriptions = messages.site.guides;
    if (descriptions.length != guides.length || guides.any((guide) => !descriptions.containsKey(guide.slug))) {
      throw FormatException('Conversion guides differ in ${locale.languageTag}');
    }
    final String home = _home(locale);

    /// Keeps the physical output path independent from the deployment prefix.
    void render(String suffix, {required String title, required String description, Guide? guide}) {
      final String path = '$home$suffix';
      pages[path] = template.renderString({
        ...messages.site.labels,
        ...messages.site.notices,
        'notice': suffix == 'notices/',
        'base': '$basePath/',
        'lang': locale.languageTag,
        'name': messages.site.name,
        'short': switch (locale) {
          AppLocale.zhHans => '简中',
          AppLocale.zhHant => '繁中',
          _ => locale.languageCode.toUpperCase(),
        },
        'alternates': [
          for (final AppLocale alternate in AppLocale.values)
            {
              'language': alternate.languageTag,
              'name': alternate.translations.site.name,
              'current': locale == alternate,
              'path': '$basePath${_home(alternate)}$suffix',
            },
        ],
        'site_origin': siteOrigin,
        'default_path': '$basePath/$suffix',
        'home': '$basePath$home',
        'website': 'https://focale-editor.app$home',
        'url': '$basePath$path',
        'editor_origin': editorOrigin,
        'repository': repository,
        'repository_files': '$repository/blob/main',
        'heading': title,
        'description': description,
        'types': guide == null ? messages.site.types : '${guide.source} → ${guide.target.shortLabel}',
        'format': guide?.target.name ?? '',
        'accept': [...inputFormats.keys, ...inputAliases].map((ext) => '.$ext').join(','),
        'sources': inputFormats.values.join(', '),
        'targets': OutputFormat.values.map((format) => format.shortLabel).join(', '),
        'routes': [
          for (final Guide item in guides)
            if (item != guide)
              {'path': '$basePath$home${item.slug}/', 'source': item.source, 'target': item.target.shortLabel},
        ],
      });
    }

    render('', title: messages.site.heading, description: messages.site.description);
    render('notices/', title: messages.site.labels['licenses']!, description: messages.site.notices['summary']!);
    for (final Guide guide in guides) {
      render(
        '${guide.slug}/',
        title: messages.site.title(source: guide.source, target: guide.target.shortLabel),
        description: descriptions[guide.slug]!,
        guide: guide,
      );
    }
  }
  return pages;
}

/// Writes generated markup exclusively to the static distribution.
void main(List<String> arguments) {
  final Map<String, String> pages = renderPages(
    editorOrigin: arguments.first,
    siteOrigin: arguments[1],
    basePath: arguments.length == 2 ? '' : arguments[2],
  );
  for (final MapEntry<String, String> page in pages.entries) {
    final File target = File('build/web${page.key}index.html');
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(page.value);
  }
  stdout.writeln('Generated ${pages.length} pages for ${AppLocale.values.length} locales.');
}
