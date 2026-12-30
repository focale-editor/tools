# Focale Compress development

See the [workspace guide](../../CONTRIBUTING.md) for builds, checks and deployment.

## Compression

- `lib/domain/compression.dart` searches actual encoded sizes. A size target
  applies to each file, before ZIP packaging. Never silently change dimensions.
- `lib/data/image_codec.dart` checks signatures and performs every trial from
  the original pixels. Keep the preview tied to the same bytes as the download.
- Set `COMPRESS_OUTPUT` to an existing directory to keep comparison screenshots from the browser test.
