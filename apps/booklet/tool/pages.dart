import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_site/site.dart';

/// URL for a physical sheet size and its folded result.
String _slug(Paper paper) => '${paper.name}-to-${paper.folded.toLowerCase().replaceAll(' ', '-')}';

/// Renders this tool's pages within the shared localized shell.
Map<String, String> renderPages({required String editorOrigin, required String siteOrigin, String basePath = ''}) =>
    toolPages<AppLocale>(
      product: 'Booklet',
      editorOrigin: editorOrigin,
      siteOrigin: siteOrigin,
      basePath: basePath,
      locales: AppLocale.values,
      baseLocale: AppLocaleUtils.instance.baseLocale,
      language: (locale) => locale.languageTag,
      components: {.pdf, .pdfCore},
      preset: 'paper',
      style: 'booklet.css',
      script: 'booklet.js',
      accept: '.pdf,application/pdf',
      labels: (locale) {
        final AppLocalizations messages = locale.translations;
        return {
          ...messages.site.labels,
          'summary': messages.site.summary,
          'heading': messages.site.heading,
          'description': messages.site.description,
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
        };
      },
      guides: (locale) {
        final site = locale.translations.site;
        return [
          for (final Paper paper in [Paper.a3, Paper.a4, Paper.a5, Paper.letter])
            (
              slug: _slug(paper),
              source: paper.label,
              target: paper.folded,
              value: paper.name,
              title: site.title(source: paper.label, target: paper.folded),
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
