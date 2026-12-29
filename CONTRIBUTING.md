# Contributing to Focale Booklet

Thanks for helping improve Focale Booklet. Report bugs and share ideas in
[Focale Community](https://github.com/focale-editor/community/issues).
Use the built-in example or a synthetic PDF when reporting printing problems.
Include the sheet size, binding, number of sheets per signature and printer mode.

## Checks

Build the site as described in the [README](README.md#run-locally), then run

```sh
dart format lib test tool
dart analyze
flutter test --no-pub
python3 tool/check_site.py
```

With the local server running, check the browser flow

```sh
npx playwright install chromium
node tool/browser_test.cjs
```

Set `CHROME` to an existing Chromium executable or `BOOKLET_ORIGIN` to an
alternate address including the deployment prefix. The test checks the actual
renderer and downloads, and rejects remote requests. Set `BOOKLET_OUTPUT` to
an existing directory to keep the PDFs and ZIP archive for inspection.

The first build resolves the locked Dart and npm dependencies and downloads
Flutter fallback fonts to `build/fallback_fonts`. Later builds can use
`python3 tool/build.py --offline` with populated caches.

## PDF changes

- Keep sheet order and printer settings in [the domain model](lib/domain/booklet.dart).
  [Selections](lib/domain/selection.dart) are one-based within each original.
  A null selection entry inserts a blank with a logical page number. A null
  [imposition](lib/domain/imposition.dart) slot is padding or unused paper.
  Faces are indexed from zero and ordered from the top left, row by row.
- [The PDF writer](lib/data/pdf_booklet.dart) is shared by previews and exports.
  Keep the original instructions and resource references intact. Never build a
  printed page from the preview bitmap.
- [The worker](tool/worker.dart) owns source PDFs by ID until removal or closure.
  Keep resource references scoped to their source document. Test both sides of
  trimmed sheets, reading spreads, signature boundaries and manual ZIP passes.
- Only valid print preferences may persist. Never include a file name, document
  identifier, page range or PDF data in browser storage.
- [The example](tool/example.dart) is generated locally. Update the README screenshot
  after visible changes. Keep the test sheet independent of the selected PDF.

## Pages and translations

- [The HTML template](web/index.html) and [notices](tool/notices.html) are rendered
  by [the page generator](tool/pages.dart) for each language and paper preset.
  Never edit generated files under `build/web`.
- Each locale has two files in `lib/i18n/<locale>`. The site uses
  `site.i18n.json` and the Flutter workspace uses `booklet.i18n.json`.
  Run `dart run slang` after edits.
- Japanese and Chinese use subsets generated from Noto Sans CJK 2.004.
  With fontTools 4.69.1 installed, refresh them after translations change.

  ```sh
  python3 tool/subset_fonts.py /path/to/NotoSansCJK-VF.ttc
  ```

## Shared assets

The static shell, file picker, locale menu, theme adapter and button label follow
[Focale Convert](https://github.com/focale-editor/convert/tree/86eb4d79a4e4452b3f8223283ba5a4419a2d7d10).
The files are checked in so neither sibling repository is required at build time.
Refresh them with `python3 tool/sync_convert.py /path/to/convert`, review the diff,
regenerate the font subsets if needed and run the checks. Keep Booklet-specific
styles and preview code in `web/booklet.css` and `web/booklet.js`.

The MIT [web theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
can also be refreshed directly with `tool/sync_theme.sh /path/to/website` and Dart Sass.
When updating PDF.js, verify the local modules, fonts, character maps and notices
in `tool/build.py` and test a document with embedded fonts.

## Deployment

The [workflow](.github/workflows/deploy.yml) checks pull requests and publishes
tested builds from `main` to GitHub Pages. Choose **Settings → Pages → Source →
GitHub Actions** in the repository. Rerun the workflow after a domain change.
If a Flutter update changes SDK pins, update Flutter, run `flutter pub get`
and commit the tested lockfile.

To deploy elsewhere, serve `build/web` over HTTPS with directory indexes and
the correct MIME types for JavaScript modules and WebAssembly. The build accepts
`--site-origin` for alternate language links, `--base-path` for a prefix such
as `/booklet`, and `--editor-origin` for the link to the Focale editor.
