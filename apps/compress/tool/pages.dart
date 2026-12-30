import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_site/site.dart';

/// Renders this tool's pages within the shared localized shell.
Map<String, String> renderPages({required String editorOrigin, required String siteOrigin, String basePath = ''}) =>
    toolPages<AppLocale>(
      product: 'Compress',
      editorOrigin: editorOrigin,
      siteOrigin: siteOrigin,
      basePath: basePath,
      locales: AppLocale.values,
      baseLocale: AppLocaleUtils.instance.baseLocale,
      language: (locale) => locale.languageTag,
      components: {.images},
      preset: 'format',
      style: 'compress.css',
      accept: '.jpg,.jpeg,.png,.webp,.avif',
      labels: (locale) {
        final AppLocalizations messages = locale.translations;
        return {
          ...messages.site.labels,
          'summary': messages.site.summary,
          'heading': messages.site.heading,
          'description': messages.site.description,
          'types': messages.site.types,
        };
      },
      guides: (locale) {
        final site = locale.translations.site;
        return [
          for (final entry in site.guides.entries)
            (
              slug: entry.key,
              source: entry.value,
              target: '',
              value: entry.key,
              title: entry.value,
              description: site.description,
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
