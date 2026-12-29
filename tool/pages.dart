import 'dart:io';

import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:mustache_template/mustache_template.dart';

/// URL for a physical sheet size and its folded result.
String _slug(Paper paper) => '${paper.name}-to-${paper.folded.toLowerCase().replaceAll(' ', '-')}';

/// Keeps the default locale at the root and other languages in subdirectories.
String _home(AppLocale locale) => locale == AppLocaleUtils.instance.baseLocale ? '/' : '/${locale.languageTag}/';

/// Renders the landing pages, paper presets and notices from one localized shell.
///
/// Search engines require the absolute [siteOrigin] in alternate language links.
Map<String, String> renderPages({required String editorOrigin, required String siteOrigin, String basePath = ''}) {
  if (basePath.isNotEmpty && !RegExp(r'^/[a-zA-Z0-9._-]+$').hasMatch(basePath)) {
    throw FormatException('Expected an empty Pages path or /repository', basePath);
  }
  // Flutter reserves double braces for substitutions made during its web build.
  const String repository = 'https://github.com/focale-editor/booklet';
  final Template notices = Template(File('tool/notices.html').readAsStringSync(), delimiters: '[[ ]]');
  final Template template = Template(
    File('web/index.html').readAsStringSync(),
    name: 'web/index.html',
    delimiters: '[[ ]]',
    partialResolver: (name) => name == 'notices' ? notices : null,
  );
  final List<Paper> presets = [Paper.a3, Paper.a4, Paper.a5, Paper.letter];
  final Map<String, String> pages = {};
  for (final AppLocale locale in AppLocale.values) {
    final AppLocalizations messages = locale.translations;
    final String home = _home(locale);

    /// Keeps the physical output path independent from the deployment prefix.
    void render(String suffix, {required String title, required String description, Paper? paper}) {
      final String path = '$home$suffix';
      pages[path] = template.renderString({
        ...messages.site.labels,
        ...messages.site.notices,
        'auto': messages.booklet.auto,
        'manual': messages.booklet.manual,
        'autoHelp': messages.booklet.autoHelp,
        'two': messages.booklet.perSide(n: 2),
        'four': messages.booklet.perSide(n: 4),
        'eight': messages.booklet.perSide(n: 8),
        'zine': messages.booklet.zine,
        'longEdge': messages.booklet.longEdge,
        'cut4': messages.booklet.cut4,
        'cut8': messages.booklet.cut8,
        'cutZine': messages.booklet.cutZine,
        'manualHelp': messages.booklet.manualHelp,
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
        'paper': paper?.name ?? '',
        'routes': [
          for (final Paper item in presets)
            if (item != paper) {'path': '$basePath$home${_slug(item)}/', 'source': item.label, 'target': item.folded},
        ],
      });
    }

    render('', title: messages.site.heading, description: messages.site.description);
    render('notices/', title: messages.site.labels['licenses']!, description: messages.site.notices['summary']!);
    for (final Paper paper in presets) {
      render(
        '${_slug(paper)}/',
        title: messages.site.title(source: paper.label, target: paper.folded),
        description: messages.site.description,
        paper: paper,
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
