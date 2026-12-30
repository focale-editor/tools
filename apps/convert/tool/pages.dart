import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:focale_site/site.dart';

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

/// Renders this tool's pages within the shared localized shell.
Map<String, String> renderPages({required String editorOrigin, required String siteOrigin, String basePath = ''}) =>
    toolPages<AppLocale>(
      product: 'Convert',
      editorOrigin: editorOrigin,
      siteOrigin: siteOrigin,
      basePath: basePath,
      locales: AppLocale.values,
      baseLocale: AppLocaleUtils.instance.baseLocale,
      language: (locale) => locale.languageTag,
      components: {.images, .pdf, .raw},
      preset: 'format',
      script: 'convert.js',
      accept: [...inputFormats.keys, ...inputAliases].map((ext) => '.$ext').join(','),
      labels: (locale) {
        final AppLocalizations messages = locale.translations;
        return {
          ...messages.site.labels,
          'summary': messages.site.summary,
          'heading': messages.site.heading,
          'description': messages.site.description,
          'types': messages.site.types,
          'sources': inputFormats.values.join(', '),
          'targets': OutputFormat.values.map((format) => format.shortLabel).join(', '),
        };
      },
      guides: (locale) {
        final site = locale.translations.site;
        return [
          for (final Guide guide in site.guides.keys.map(parseGuide))
            (
              slug: guide.slug,
              source: guide.source,
              target: guide.target.shortLabel,
              value: guide.target.name,
              title: site.title(source: guide.source, target: guide.target.shortLabel),
              description: site.guides[guide.slug]!,
            ),
        ];
      },
    );

/// Builds the static, crawlable distribution.
void main(List<String> arguments) => writePages(
  renderPages(
    editorOrigin: arguments.first,
    siteOrigin: arguments[1],
    basePath: arguments.length == 2 ? '' : arguments[2],
  ),
);
