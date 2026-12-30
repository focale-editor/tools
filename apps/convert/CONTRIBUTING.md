# Focale Convert development

See the [workspace guide](../../CONTRIBUTING.md) for builds, checks and deployment.

- To feature a conversion, add a key such as `heic-to-jpg` to `guides(map)` in every
  language. Extensions must exist in `lib/conversion/formats.dart`.
- For layered formats, decode the file with its codec package and translate the
  document to a Focale Compose scene in `lib/conversion`: `photoshop.dart`,
  `xcf.dart` or `projects.dart`. Reject unsupported appearances rather than
  substituting a cached thumbnail.

To test the handoff locally, build the editor with
`--dart-define=FOCALE_CONVERT_ORIGIN=http://127.0.0.1:8768` and the converter with
`--editor-origin http://127.0.0.1:8769`. Then set `EDITOR_ORIGIN` to that editor
address for the browser test.
