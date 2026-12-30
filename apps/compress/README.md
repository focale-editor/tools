<h1 align="center">Focale Compress</h1>

<p align="center">
  Reduce image file sizes and inspect the results without uploading your photos.
</p>

<p align="center">
  <a href="https://compress.focale-editor.app"><strong>Open Focale Compress</strong></a> ·
  <a href="https://focale-editor.app">Focale</a> ·
  <a href="https://github.com/focale-editor/community">Community & support</a> ·
  <a href="../../CONTRIBUTING.md">Contributing</a>
</p>

![Comparing an original mountain landscape with its compressed image in Focale Compress.](../../.github/assets/compress.webp)

## What you can do

- **Compare the actual file.** Drop a picture, paste one or use the file picker.
  Move the divider to compare the original and the encoded result. Zoom in and
  drag to inspect fine details on both sides at once.
- **Choose a quality or a target size.** Start at 82% quality or set a limit
  in KiB per picture. The target search keeps the highest quality it finds
  under the limit. If the file is still too large, a warning appears. Allow
  smaller dimensions to try again at lower resolutions.
- **Keep the format or choose a new one.** JPEG, PNG, WebP and AVIF are supported
  for both input and output. JPEG places transparent areas on white.
- **Reduce the PNG palette.** PNG preserves the decoded 8-bit pixels by default.
  Choose a limit from 2 to 256 colors for a smaller indexed PNG. Similar shades
  and levels of transparency may merge. Check the preview, especially on
  gradients. With a target size, Compress tries smaller palettes before
  reducing dimensions.
- **Process a batch.** Select up to 20 files, step through them with the arrows
  and save individual pictures or download the successful results as a ZIP.
- **Use your language.** English, French, German, Spanish, Italian, Japanese,
  Polish, Brazilian Portuguese, Russian, and Simplified and Traditional Chinese
  are available.

## What to expect

With the original format selected, Compress keeps the original bytes whenever
encoding would not reduce the file size. A change of format can produce a
larger file. The size shown is the actual download size of the picture.

Only still images are supported. Each input can contain up to 24 million pixels
and weigh up to 64 MiB. The combined outputs can weigh up to 96 MiB. Browser
memory limits can be lower. Keep the originals for editing and archiving.
Re-encoded pictures use 8 bits per channel and omit color profiles and
metadata. Files kept unchanged retain all their original information.

## Privacy

Your images stay in the browser. The site serves its own fonts and WebAssembly
codecs. No account, upload or image processing server is required.

## How it works

The localized HTML picker starts Flutter on demand. [Imcodec](https://github.com/focale-editor/imcodec)
and [ImcodecNative](https://github.com/focale-editor/imcodec-native) inspect the
input and run the codecs in a Web Worker. [Animcodec](https://github.com/focale-editor/animcodec)
identifies animated PNG and WebP files before processing.

## Development

From the repository root run `python3 tool/build.py compress`.
See [local setup](../../README.md#run-locally), the [workspace guide](../../CONTRIBUTING.md)
and [application notes](CONTRIBUTING.md).

## License

Focale Compress uses [GPL-3.0-only](../../LICENSE). The [shared packages](../../packages)
use the MIT license. See [third-party notices](https://compress.focale-editor.app/notices/).
