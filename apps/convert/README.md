<h1 align="center">Focale Convert</h1>

<p align="center">
  Convert pictures, layered documents and vector artwork without uploading them.
</p>

<p align="center">
  <a href="https://convert.focale-editor.app"><strong>Open Focale Convert</strong></a> ·
  <a href="https://focale-editor.app">Focale</a> ·
  <a href="https://github.com/focale-editor/community">Community & support</a> ·
  <a href="../../CONTRIBUTING.md">Contributing</a>
</p>

![A PNG landscape converted to WebP, with its preview, the output formats and the quality setting.](../../.github/assets/convert.webp)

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
  and color profiles. JPEG replaces transparency with white.
- GIF, APNG and WebP preserve animations when converting between these formats.
  Other outputs use the first frame. Animated conversions are limited to 500
  frames and 192 MiB of decoded data.
- ICO and ICNS imports use the largest supported image. Exports keep the
  aspect ratio and center the artwork on transparent squares. A single file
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
  effects and colors may differ from the original application.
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
pages. [PdfCore](https://github.com/focale-editor/pdfcore) writes PDF documents
at 96 dpi and preserves image transparency.

## Development

From the repository root run `python3 tool/build.py convert`.
See [local setup](../../README.md#run-locally), the [workspace guide](../../CONTRIBUTING.md)
and [application notes](CONTRIBUTING.md).

## License

Focale Convert uses [GPL-3.0-only](../../LICENSE). The [shared packages](../../packages)
use the MIT license. See [third-party notices](https://convert.focale-editor.app/notices/).
