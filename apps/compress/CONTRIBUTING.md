# Focale Compress development

See the [workspace guide](../../CONTRIBUTING.md) for builds, checks and deployment.

## Compression

- `lib/domain/compression.dart` searches actual encoded sizes. A size target
  applies to each file, before ZIP packaging. Never silently change dimensions.
- `lib/data/image_codec.dart` checks signatures and performs every trial from
  the original pixels. Keep the preview tied to the same bytes as the download.
- `lib/data/png_palette.dart` quantizes RGBA in the worker. `lib/data/indexed_png.dart`
  packs 1-, 2-, 4- or 8-bit indices and measures each trial with ZCodec.
  All trials at the same resolution share the original histogram.
- Set `COMPRESS_OUTPUT` to an existing directory to keep comparison screenshots from the browser test.
