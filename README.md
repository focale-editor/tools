<p align="center">
  <a href="https://convert.focale-editor.app">
    <img src=".github/assets/focale.png" alt="Focale logo" width="112" height="112">
  </a>
</p>

<h1 align="center">Focale Convert</h1>

<p align="center">
  Convert pictures, layered documents and vector artwork without uploading them.
</p>

<p align="center">
  <a href="https://github.com/focale-editor/convert/actions/workflows/deploy.yml"><img src="https://img.shields.io/github/actions/workflow/status/focale-editor/convert/deploy.yml?branch=main&style=flat-square&label=build" alt="Build status"></a>
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/built_with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Built with Flutter"></a>
  <a href="#privacy"><img src="https://img.shields.io/badge/processing-on_device-354056?style=flat-square" alt="Processing: on device"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-538BD5?style=flat-square" alt="License: GPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://convert.focale-editor.app"><strong>Open Focale Convert</strong></a> ·
  <a href="https://focale-editor.app">Focale</a> ·
  <a href="https://github.com/focale-editor/community">Community & support</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

![A PNG landscape converted to WebP, with its preview, the output formats and the quality setting.](.github/assets/convert.webp)

## What you can do

- **Convert in batches.** Pick, drop or paste up to 20 files, then download them
  one by one or as a ZIP. Add files or cancel at any time.
- **Open modern and professional formats.** Read HEIC, AVIF, JPEG XL, OpenEXR
  and supported camera RAW files directly in the browser.
- **Turn a logo into paths.** Trace a simple dark mark into an editable SVG,
  including its holes.
- **Continue in Focale.** Send the original to the
  [Focale editor](https://web.focale-editor.app) when it needs more than a conversion.
- **Use your language.** The site is available in English, French, German, Spanish,
  Italian, Japanese, Polish, Brazilian Portuguese, Russian, and Simplified and
  Traditional Chinese.

## Supported formats

| Format | Read | Write |
| --- | :---: | :---: |
| PNG, JPEG, WebP, AVIF, HEIC, JPEG XL, TIFF, QOI | ✓ | ✓ |
| ICO, ICNS | ✓ | ✓ |
| SVG, SVGZ | ✓ | ✓ |
| GIF, APNG, BMP, TGA, OpenEXR | ✓ | ✓ |
| PSD, PSB, XCF, PDF | ✓ | ✓ |
| Focale (.focale), FVector (.fvector) | ✓ | ✓ |
| Camera RAW, PDF-compatible Illustrator (.ai) | ✓ | |

Keep your originals. Convert targets screen images and supports a subset of
each document format.

- The raster pipeline uses 8 bits per channel and discards original metadata
  and colour profiles. JPEG replaces transparency with white.
- GIF, APNG and WebP preserve animations when converting between these formats.
  Other outputs use the first frame. Animated conversions are limited to 500
  frames and 192 MiB of decoded data.
- ICO and ICNS imports use the largest supported image. Exports keep the
  aspect ratio and centre the artwork on transparent squares. A single file
  contains standard sizes up to 256 px for ICO or 1024 px for ICNS. Raster
  artwork is never enlarged. ICNS images stored solely as JPEG 2000 are
  unsupported.
- PSD and PSB files use the merged image saved by Photoshop when available.
  When Photoshop marks it as missing, Convert composes 8-bit RGB and grayscale
  layers from their stored pixels. It supports opacity, blend modes, groups,
  clipping, raster masks, selected adjustments, fills and layer effects.
  Vector masks and some adjustments still require a merged image.
- XCF imports include gzip, bzip2 and xz wrappers. Some GIMP blend modes,
  floating selections and live filters are unsupported. Photoshop and GIMP
  effects and colours may differ from the original application.
- Focale photo projects support version 1 RGB8 sRGB raster layers, simple
  masks, groups and integer translations. PSD, PSB, XCF and Focale exports
  each contain one rendered layer. They do not preserve the source layer tree.
- FVector imports support simple shapes, paths, groups and solid paints.
  Export to FVector traces a monochrome path. Export to SVG or SVGZ keeps
  supported FVector geometry.
- PDF and PDF-compatible Illustrator inputs use the first page at 96 dpi.
  PDF exports contain one page with a raster image. Older Illustrator files
  without an embedded PDF are unsupported.
- RAW development uses LibRaw's default settings. Support depends on the
  camera and file variant.
- SVG files without absolute dimensions take their size from the `viewBox`, with
  a longest side between 512 and 4096 pixels.
- Converting between SVG and SVGZ keeps the markup, including scripts and external
  references. Treat the result of an untrusted file as untrusted.
- Each file can weigh 64 MiB and each picture can have 24 million pixels. The
  results of a batch can total 96 MiB. The browser may impose lower limits.

## Privacy

Conversions run in your browser, with no account, upload or conversion server.
Codecs and fonts come from the site itself. A file only reaches the Focale editor,
in another tab, when you choose to edit it there.

## Run locally

You need Flutter 3.50 or later, Python 3.11 or later, Node.js 22.13 or later
with npm, and Git read access to
the private Focale Compose repository while this integration is experimental.

```sh
git clone https://github.com/focale-editor/convert.git
cd convert
python3 tool/build.py
python3 -m http.server 8768 --bind 127.0.0.1 --directory build/web
```

Then open <http://127.0.0.1:8768/>. The [contributing guide](CONTRIBUTING.md) covers
tests, translations and deployment.

## How it works

The pages are static HTML, so you can pick a file before the application loads.
Flutter then starts inside the page, and the heavy work runs in Web Workers.
Several Focale packages do the conversion:

- [Animcodec](https://github.com/focale-editor/animcodec) reads and writes GIF, APNG and WebP animations.
- [Focale Compose](https://github.com/focale-editor/compose) composites Photoshop, GIMP and Focale layers.
- [Imcodec](https://github.com/focale-editor/imcodec) inspects image metadata and handles portable codecs, including ICO and ICNS.
- [ImcodecNative](https://github.com/focale-editor/imcodec-native) decodes and encodes pictures with WebAssembly codecs.
- [PsdKit](https://github.com/focale-editor/psdkit) reads and writes Photoshop files.
- [XcfKit](https://github.com/focale-editor/xcfkit) reads and writes GIMP files.
- [RawKit](https://github.com/focale-editor/rawkit) develops camera RAW files.
- [SvgKit](https://github.com/focale-editor/svgkit) reads and writes SVG and SVGZ.

[PDF.js](https://github.com/mozilla/pdf.js) renders PDF and compatible Illustrator
pages. The [pdf](https://pub.dev/packages/pdf) package writes PDF documents.

## License

Focale Convert is available under [GPL-3.0-only](LICENSE). The
[sources shared with the editor](lib/shared) and the
[website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
use the MIT license. Third-party fonts and codecs keep their own licenses, listed on
the [notices page](https://convert.focale-editor.app/notices/).
