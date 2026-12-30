<p align="center">
  <a href="https://focale-editor.app">
    <img src=".github/assets/focale.png" alt="Focale logo" width="112" height="112">
  </a>
</p>

<h1 align="center">Focale Tools</h1>

<p align="center">
  Convert artwork, shrink photos and prepare printable booklets in your browser.
</p>

<p align="center">
  <a href="https://github.com/focale-editor/tools/actions/workflows/deploy.yml"><img src="https://img.shields.io/github/actions/workflow/status/focale-editor/tools/deploy.yml?branch=main&style=flat-square&label=build" alt="Build status"></a>
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/built_with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Built with Flutter"></a>
  <a href="#privacy"><img src="https://img.shields.io/badge/processing-on_device-354056?style=flat-square" alt="Processing on device"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/apps-GPL--3.0--only-538BD5?style=flat-square" alt="Applications under GPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://convert.focale-editor.app"><strong>Convert</strong></a> ·
  <a href="https://compress.focale-editor.app"><strong>Compress</strong></a> ·
  <a href="https://booklet.focale-editor.app"><strong>Booklet</strong></a> ·
  <a href="https://github.com/focale-editor/community">Community & support</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

| Tool | What you can do | Guide |
| --- | --- | --- |
| [Convert](https://convert.focale-editor.app) | Change image formats, export icons, convert layered documents and trace artwork. | [Supported formats](apps/convert) |
| [Compress](https://compress.focale-editor.app) | Compare a photo with its compressed version, set a target size and download a batch. | [Compression options](apps/compress) |
| [Booklet](https://booklet.focale-editor.app) | Arrange PDF pages, check both sides of each sheet and print a booklet or mini-zine. | [Printing instructions](apps/booklet) |

The tools speak English, French, German, Spanish, Italian, Japanese, Polish,
Portuguese, Russian, and Simplified and Traditional Chinese.

## Privacy

Your files stay on your device. Each site serves its own scripts, fonts and
codecs. Flutter starts when you select a file. Web Workers handle the heavier
operations. You can explicitly send an original from Convert to the Focale
editor in another tab.

## Run locally

Use Flutter 3.50 or later with Dart 3.14, Node.js 24 with npm, Python 3.11 or
later and Git. From the repository root, build and serve one application.

```sh
git clone https://github.com/focale-editor/tools.git
cd tools
python3 tool/build.py compress
python3 -m http.server 8772 --bind 127.0.0.1 --directory apps/compress/build/web
```

Open <http://127.0.0.1:8772/>. Substitute `convert` or `booklet` in both paths
to try another tool. Run `python3 tool/build.py` to build all three sites.

## Licenses

The applications use [GPL-3.0-only](LICENSE). The shared packages
[focale_tools](packages/focale_tools), [focale_site](packages/focale_site)
and [focale_raster](packages/focale_raster) use the MIT license.
Fonts, the [website theme](https://github.com/focale-editor/website/tree/main/packages/focale-web-theme)
and third-party libraries retain their own licenses. Each tool links to its
notices and the corresponding sources.
