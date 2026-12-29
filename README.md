# Focale Convert

Convert pictures, Photoshop composites and vector artwork in the browser.
The static page accepts files by picker, drag and drop or paste. Flutter loads
on first use. Conversion requests stay on the device. No account or API server
is required.

## Run locally

Use Flutter 3.50 or later with Dart 3.14 and Python 3.11 or later.

```sh
python3 tool/build.py
python3 -m http.server 8768 --bind 127.0.0.1 --directory build/web
```

Open [the homepage](http://127.0.0.1:8768/) or
[the French page](http://127.0.0.1:8768/fr/). Home, guides, notices and
the conversion workspace support English, French, German, Spanish, Italian,
Japanese, Polish, Brazilian Portuguese, Russian, Simplified Chinese and
Traditional Chinese. The root follows the browser language or an explicit
selection saved on this device. The build uses the checked-in
Pub lockfile and theme distribution. Add `--offline` to use an already
populated package cache. A checkout of the editor or website is unnecessary.

## What gets converted

- Still pictures use Imcodec and ImcodecNative. Imports include PNG, JPEG,
  WebP, HEIC/HEIF, AVIF, JPEG XL, TIFF, QOI, OpenEXR, GIF, BMP and TGA.
  Raster exports are PNG, JPEG, WebP, AVIF, HEIC, JPEG XL, TIFF and QOI.
- PsdKit reads the saved composite of PSD and PSB files. Layers are not
  reconstructed when that composite is missing.
- SvgKit reads SVG and SVGZ. Conversion between the two retains markup,
  including external references. Treat the output as untrusted artwork.
  Rasterization uses the browser's image renderer with local fonts.
- Converting pixels to SVG or SVGZ traces filled black contours on transparency.
  Start with a simple mark on white. The threshold controls which pixels belong
  to the mark. The output contains editable paths, including holes.
- Raster output uses 8-bit channels and discards metadata and colour profiles.
  Animations contribute one frame. JPEG uses a white background.
  This workflow targets screen images. Keep the original for colour-critical,
  HDR, animation or layered editing.

A queue accepts 20 files, up to 64 MiB per file, 24 million pixels per
bitmap, 8 MiB of decompressed SVG and 96 MiB of combined results. Single-file
previews are limited to 8 MiB of input or output. The browser may impose
lower limits. ZIP downloads include successful files only.

## Development

```sh
flutter pub get --enforce-lockfile
dart run slang
dart analyze
flutter test --no-pub
node tool/browser_test.cjs
```

The browser check requires Node.js, Playwright and a running local build.
Install Playwright in a development directory with `npm install --no-save
--package-lock=false playwright`, then use `npx playwright install chromium`
or set `CHROME` to an existing Chromium executable. Set `CONVERT_ORIGIN`
to change the preview URL. The check downloads real images and an archive
and fails on remote requests or form submissions from the converter.

The build generates the Slang catalogues, compiles Flutter and its worker
and renders `web/index.html` once per locale and guide into `build/web`.
For a page-only refresh after a build, run `dart run slang` then
`dart --disable-dart-dev tool/pages.dart https://web.focale-editor.app`.
The last command runs the pure Dart template renderer without compiling
native codecs for the host machine.

For a local editor test build the editor with
`--dart-define=FOCALE_CONVERT_ORIGIN=http://127.0.0.1:8768` and the converter
with `--editor-origin http://127.0.0.1:8769`. Set `EDITOR_ORIGIN` to the same
editor URL for the optional cross-window check.

## Deployment

The [Pages workflow](.github/workflows/deploy.yml) checks pull requests and
publishes successful builds on pushes to `main` or manual runs on `main`.
In the repository, select **Settings → Pages → Source → GitHub Actions**.
The build reads the repository path from Pages. Configure a custom domain
in Pages settings and rerun the workflow after a domain change.

For a local test of repository-prefixed hosting, run the following commands
and serve the contents of `build/web` at `/convert/`.

```sh
python3 tool/build.py --base-path /convert
python3 tool/check_site.py --base-path /convert
```

For hosting at the root, omit `--base-path`. Use HTTPS with
directory indexes, WebAssembly served as `application/wasm` and JavaScript
modules served as JavaScript. Keep the generated notices and runtime
assets together. The default editor is `https://web.focale-editor.app`.
Its matching converter origin is `https://convert.focale-editor.app`.
For a different host, build Focale Web with `FOCALE_CONVERT_ORIGIN` set to
that exact origin. A dedicated domain keeps the editor trust boundary
separate from other projects hosted on the same GitHub Pages origin.
Editing the original requires both applications to support the handoff and
the browser to allow pop-ups and opener communication. No file is sent when
the user simply follows the editor link in the header.

## Code and licensing

The site, Flutter app and build tools use [GPL-3.0-only](LICENSE).
[Dart sources shared with the editor](lib/shared) and the
[website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
use the MIT license. The converter is a single Flutter project.
Focale artwork identifies the project. Third-party fonts and codecs retain
their licenses. See [the notices](http://127.0.0.1:8768/notices/) in the local preview.

See the [maintenance guide](docs/README.md) for shared code and artifacts.
