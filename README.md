<p align="center">
  <a href="https://convert.focale-editor.app">
    <img src=".github/assets/focale.png" alt="Focale logo" width="112" height="112">
  </a>
</p>

<h1 align="center">Focale Convert</h1>

<p align="center">
  Convert pictures, Photoshop files and vector artwork without uploading them.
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
  and Photoshop files directly in the browser.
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
| PSD, PSB | ✓ | |
| GIF, BMP, TGA, OpenEXR | ✓ | |

Focale Convert targets screen images. Keep your originals, and note that:

- Pictures are exported in 8 bits, without metadata or colour profiles. Only one
  frame of an animation is converted. Transparent areas become white in JPEG.
- ICO and ICNS imports use the largest supported image. Exports keep the
  aspect ratio and centre the artwork on transparent squares. A single file
  contains standard sizes up to 256 px for ICO or 1024 px for ICNS. Raster
  artwork is never enlarged. ICNS images stored solely as JPEG 2000 are
  unsupported.
- PSD and PSB files need the merged image saved by Photoshop.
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

You need Flutter 3.50 or later and Python 3.11 or later.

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

- [Animcodec](https://github.com/focale-editor/animcodec) detects animations in GIF, PNG and WebP files.
- [Imcodec](https://github.com/focale-editor/imcodec) inspects image metadata and handles portable codecs, including ICO and ICNS.
- [ImcodecNative](https://github.com/focale-editor/imcodec-native) decodes and encodes pictures with WebAssembly codecs.
- [PsdKit](https://github.com/focale-editor/psdkit) reads Photoshop files.
- [SvgKit](https://github.com/focale-editor/svgkit) reads and writes SVG and SVGZ.

## License

Focale Convert is available under [GPL-3.0-only](LICENSE). The
[sources shared with the editor](lib/shared) and the
[website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
use the MIT license. Third-party fonts and codecs keep their own licenses, listed on
the [notices page](https://convert.focale-editor.app/notices/).
