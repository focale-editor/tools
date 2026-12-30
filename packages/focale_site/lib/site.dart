import 'dart:convert';
import 'dart:io';

import 'package:focale_site/i18n/strings.g.dart';
import 'package:mustache_template/mustache_template.dart';

/// Components with notices and labels specific to their functionality.
enum Component {
  /// Native image codecs for Convert and Compress.
  images,

  /// PDF.js viewer and fonts.
  pdf,

  /// PdfCore document writer.
  pdfCore,

  /// LibRaw camera formats.
  raw,
}

/// Reads the components of a [tool], also used to assemble and check its distribution.
Set<Component> toolComponents(String tool) {
  final Object? tools = jsonDecode(File('../../packages/focale_site/components.json').readAsStringSync());
  return {
    for (final Object? name in (tools as Map<String, dynamic>)[tool] as List) Component.values.byName(name as String),
  };
}

/// Finds the shared labels without silently falling back to another locale.
AppLocalizations$site$en siteLabels(String language) =>
    AppLocale.values.singleWhere((locale) => locale.languageTag == language).translations.site;

/// Localized landing page, optional preset and help labels for one tool.
typedef Page = ({String slug, String title, String description, String value, String source, String target});

/// Creates the pages of one tool for the given origins and optional hosting prefix.
typedef PageRenderer = Map<String, String> Function({
  required String editorOrigin,
  required String siteOrigin,
  String basePath,
});

/// Renders the same navigation, drop zone, notices and alternate paths for each tool.
Map<String, String> toolPages<L>({
  required String product,
  required String editorOrigin,
  required String siteOrigin,
  required String basePath,
  required String accept,
  required String preset,
  required List<L> locales,
  required L baseLocale,
  required String Function(L) language,
  required Map<String, String> Function(L) labels,
  required List<Page> Function(L) guides,
  String? script,
  String? style,
}) {
  if (basePath.isNotEmpty && !RegExp(r'^/[a-zA-Z0-9_-][a-zA-Z0-9._-]*$').hasMatch(basePath)) {
    throw FormatException('Expected an empty Pages path or /repository', basePath);
  }
  final String tool = product.toLowerCase();
  final Set<Component> components = toolComponents(tool);
  const String repository = 'https://github.com/focale-editor/tools';
  const String templates = '../../packages/focale_site/templates';
  String name(L locale) => siteLabels(language(locale)).name;
  String home(L locale) => locale == baseLocale ? '/' : '/${language(locale)}/';
  Template partial(String file) => Template(File('$file.html').readAsStringSync(), delimiters: '[[ ]]');
  final Map<String, Template> parts = {'notices': partial('$templates/notices'), 'help': partial('tool/details')};
  final Template template = Template(
    File('$templates/index.html').readAsStringSync(),
    name: '$templates/index.html',
    delimiters: '[[ ]]',
    partialResolver: (key) => parts[key],
  );
  final Map<String, String> pages = {};
  final Set<String> slugs = guides(baseLocale).map((page) => page.slug).toSet();
  for (final L locale in locales) {
    final String root = home(locale);
    final String tag = language(locale);
    final shared = siteLabels(tag);
    final Map<String, String> text = {
      ...shared.common,
      if (components.contains(Component.images)) ...shared.images,
      ...labels(locale),
    };
    final List<Page> routes = guides(locale);
    if (routes.length != slugs.length || !routes.map((page) => page.slug).toSet().containsAll(slugs)) {
      throw FormatException('Presets differ in $tag');
    }
    void render(String suffix, String heading, String description, [Page? page]) {
      final String path = '$root$suffix';
      pages[path] = template.renderString({
        'types': false,
        'example': false,
        ...text,
        'product': product,
        'tool': tool,
        'preset': preset,
        'value': page?.value ?? '',
        'accept': accept,
        'script': script ?? false,
        'style': style ?? false,
        for (final Component component in Component.values) component.name: components.contains(component),
        'notice': suffix == 'notices/',
        'base': '$basePath/',
        'lang': tag,
        'name': name(locale),
        'short': switch (tag) {
          'zh-Hans' => '简中',
          'zh-Hant' => '繁中',
          _ => tag.split('-').first.toUpperCase(),
        },
        'alternates': [
          for (final L alternate in locales)
            {
              'language': language(alternate),
              'name': name(alternate),
              'current': locale == alternate,
              'path': '$basePath${home(alternate)}$suffix',
            },
        ],
        'site_origin': siteOrigin,
        'default_path': '$basePath/$suffix',
        'home': '$basePath$root',
        'website': 'https://focale-editor.app$root',
        'url': '$basePath$path',
        'editor_origin': editorOrigin,
        'repository': repository,
        'repository_files': '$repository/blob/main',
        'heading': heading,
        'description': description,
        if (page != null && page.target.isNotEmpty && text.containsKey('types'))
          'types': '${page.source} → ${page.target}',
        'routes': [
          for (final Page item in routes)
            if (item != page)
              {
                'path': '$basePath$root${item.slug}/',
                'source': item.source,
                'target': item.target.isEmpty ? false : item.target,
              },
        ],
      });
    }

    render('', text['heading']!, text['description']!);
    render('notices/', text['licenses']!, text['summary']!);
    for (final Page page in routes) {
      if (!RegExp(r'^[a-z0-9-]+$').hasMatch(page.slug) || page.slug == 'notices') {
        throw FormatException('Invalid route: ${page.slug}');
      }
      render('${page.slug}/', page.title, page.description, page);
    }
  }
  return pages;
}

/// Writes only to the distribution directory after Flutter builds the app.
///
/// The [arguments] are the editor origin, the site origin and an optional prefix.
void writePages(List<String> arguments, PageRenderer renderPages) {
  final Map<String, String> pages = renderPages(
    editorOrigin: arguments[0],
    siteOrigin: arguments[1],
    basePath: arguments.length == 2 ? '' : arguments[2],
  );
  for (final MapEntry<String, String> page in pages.entries) {
    final File target = File('build/web${page.key}index.html');
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(page.value);
  }
  stdout.writeln('Generated ${pages.length} pages.');
}
