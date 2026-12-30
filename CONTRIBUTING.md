# Contributing to Focale Tools

Report bugs and share ideas in [Focale Community](https://github.com/focale-editor/community/issues).
Use a synthetic or public example when reporting problems with a file.

## Workspace

Dart resolves all three apps and the shared packages from the root
[Pub workspace](pubspec.yaml). Commit one `pubspec.lock` and one
`package-lock.json`. Changes to a package apply immediately to every consumer.

| Package | Responsibility |
| --- | --- |
| [focale_tools](packages/focale_tools) | ForUI theme, responsive workspace, controls, application startup, browser files, one-off workers, downloads, ZIPs, image labels and fonts |
| [focale_site](packages/focale_site) | HTML templates, shared translations, picker, language switcher, PDF.js rendering, notices, branding and Flutter bootstrap |
| [focale_raster](packages/focale_raster) | Shared image limits, still image encoding and decoding, browser worker cancellation |

Each app owns its workflow, help text, presets, tests and optional web scripts.
The [build](tool/build.py) stages Flutter's two generated inputs in the app's
`web/` directory and assembles the distribution in `apps/<tool>/build/web`.
Edit [the templates](packages/focale_site/templates) directly.
[components.json](packages/focale_site/components.json) lists the tools with the
components that decide their assets, notices and checks. Each distribution
contains everything it needs to run on its own domain.

## Checks

From the repository root, use `python3 tool/build.py --prepare-only` for
dependencies and Slang generation, or build the sites for the full check.

```sh
python3 tool/build.py
dart format --output=none --set-exit-if-changed apps packages tool
dart analyze
for project in packages/focale_tools apps/*; do (cd "$project" && flutter test --no-pub) || exit 1; done
python3 tool/check_site.py
npx playwright install --only-shell chromium
python3 tool/browser_test.py
```

Pass a tool name to any of the three Python commands to check just one site.
The first build downloads Flutter fallback fonts into `build/fallback_fonts`.
Use `--offline` with populated caches. Set `CHROME` to test an existing Chromium
binary. The browser checks run against local HTTP servers and exercise actual
previews and downloads. They flag unexpected remote requests. Their common
helpers are in [browser.cjs](tool/browser.cjs).

## Translations and assets

- Slang reads `lib/i18n/<locale>/*.i18n.json` in each app and package.
  The build stages [one Slang configuration](tool/slang.yaml) for all catalogs.
  Shared navigation and license strings live in `focale_site`. Shared image
  controls live in `focale_tools`. Run `dart run slang` inside a changed
  project or regenerate all catalogs with the preparation command above.
- After changing Japanese or Chinese text, regenerate the regional subsets
  with fontTools 4.69.1 and Noto Sans CJK 2.004. Run
  `python3 tool/subset_fonts.py /path/to/NotoSansCJK-VF.ttc`.
- Refresh the [Focale website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
  with `tool/sync_theme.sh /path/to/website` and Dart Sass. Check the font
  notices under `packages/focale_site/web/notices` when updating fonts.
- The editor copies the MIT sources in `packages/focale_tools/lib/shared`. Its
  repository owns the import script, so keep them independent of app-specific code.
- Convert and Booklet use the same PDF.js distribution and
  [page renderer](packages/focale_site/pdfjs/render.mjs). When changing them,
  check the local modules, fonts, decoders, licenses and previews in both apps.

## Deployment

The [GitHub Actions workflow](.github/workflows/deploy.yml) checks pull requests
and deploys each passing site from `main` to its Cloudflare Pages project.
A manual run can select one tool. Each project uses Direct Upload with `main`
as the production branch.

| App | Cloudflare project | Custom domain |
| --- | --- | --- |
| Convert | `focale-convert` | `convert.focale-editor.app` |
| Compress | `focale-compress` | `compress.focale-editor.app` |
| Booklet | `focale-booklet` | `booklet.focale-editor.app` |

Configure the repository secrets `CLOUDFLARE_ACCOUNT_ID` and
`CLOUDFLARE_API_TOKEN`. Scope the token to Pages editing for the hosting account.
See [Cloudflare's CI guide](https://developers.cloudflare.com/pages/how-to/use-direct-upload-with-continuous-integration/).

For alternate hosting use `--site-origin` for language links, `--editor-origin`
for the editor and `--base-path` for an optional directory prefix. Pass the
same prefix to the site check. The editor accepts handoffs only from its
configured `FOCALE_CONVERT_ORIGIN`. Keep Convert on a dedicated origin.
