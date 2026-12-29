# Contributing to Focale Convert

Thanks for helping improve Focale Convert. Report bugs and share ideas in
[Focale Community](https://github.com/focale-editor/community/issues). Do not attach
private pictures to a public report.

## Checks

Build the site first, as described in the [README](README.md#run-locally), then run:

```sh
dart format lib test tool
dart analyze
flutter test --no-pub
python3 tool/check_site.py
```

The browser test needs Node.js and the local server from the README:

```sh
npm install --no-save --package-lock=false playwright
npx playwright install chromium
node tool/browser_test.cjs
```

It converts real files and fails on any remote request. Set `CHROME` to use an
existing Chromium, and `CONVERT_ORIGIN` to test another address.

The first build downloads the fallback fonts into `build/fallback_fonts`. Later
builds can use `--offline`. After a change limited to the pages, run:

```sh
dart run slang
dart --disable-dart-dev tool/pages.dart https://web.focale-editor.app https://convert.focale-editor.app
```

## Pages and translations

- `web/index.html` is the Mustache template of every page, and `tool/notices.html`
  holds the content of the notices page. Never edit the generated `build/web`.
- Each language has two files in `lib/i18n/<locale>`: `site.i18n.json` for the pages
  and `converter.i18n.json` for the Flutter workspace. A new directory with both
  files adds a language.
- To feature a conversion, add a key such as `heic-to-jpg` to `guides(map)` in every
  language. Extensions must exist in `lib/conversion/formats.dart`.
- Japanese and Chinese texts use small font subsets. After changing them, install
  fontTools 4.69.1 and refresh the subsets from Noto Sans CJK 2.004:

  ```sh
  python3 tool/subset_fonts.py /path/to/NotoSansCJK-VF.ttc
  ```

## Shared code and dependencies

- The Focale editor uses copies of `lib/shared`. Its repository owns the
  synchronization tool, so keep these files free of converter-specific code.
- The theme comes from the
  [website repository](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme).
  Refresh it with `tool/sync_theme.sh /path/to/website`, which needs Dart Sass.
- ImcodecNative is pinned because the converter relies on two internals of 0.2.12:
  its asynchronous encoder and its worker factory, used for cancellation. When
  updating it, check `lib/conversion/raster.dart`, `lib/data/codec_worker.dart` and
  the version in `tool/notices.html`, then run the browser test.
- The build runs `npm ci` in `build/pdfjs` to bundle PDF.js, fonts and decoders
  from the lockfile. Keep these assets on the same origin. Test PDF and RAW
  files in the browser when upgrading the relevant dependencies.
- For layered formats, decode the file with its codec package and translate the
  document to a Focale Compose scene in `lib/conversion`: `photoshop.dart`,
  `xcf.dart` or `projects.dart`. Reject unsupported appearances rather than
  substituting a cached thumbnail.
- Keep the notices in `web/notices` in sync with the bundled fonts.

## Deployment

The workflow uses the latest stable Flutter. If `pub get --enforce-lockfile` fails after
a Flutter release, upgrade Flutter, run `flutter pub get` and commit `pubspec.lock`.

The [workflow](.github/workflows/deploy.yml) checks pull requests and publishes `main`
to GitHub Pages. Select **Settings → Pages → Source → GitHub Actions** in the
repository, and run the workflow again after a domain change.

For another host, serve `build/web` over HTTPS with directory indexes and
`application/wasm` for WebAssembly. These options of `tool/build.py` adapt the build:

| Option | Purpose |
| --- | --- |
| `--site-origin` | Public origin, used in links between languages |
| `--base-path` | Path prefix, such as `/convert` |
| `--editor-origin` | Focale Web address that receives originals |

Focale Web only accepts files from the origin set in its own
`FOCALE_CONVERT_ORIGIN` build variable. Prefer a dedicated domain: projects on the same
GitHub Pages origin would share that trust.

To test the handoff locally, build the editor with
`--dart-define=FOCALE_CONVERT_ORIGIN=http://127.0.0.1:8768` and the converter with
`--editor-origin http://127.0.0.1:8769`. Then set `EDITOR_ORIGIN` to that editor
address for the browser test.
