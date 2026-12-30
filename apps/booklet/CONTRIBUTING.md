# Focale Booklet development

See the [workspace guide](../../CONTRIBUTING.md) for builds, checks and deployment.

## PDF changes

- Keep sheet order and printer settings in [the domain model](lib/domain/booklet.dart).
  [Selections](lib/domain/selection.dart) are one-based within each original.
  A null selection entry inserts a blank with a logical page number. A null
  [imposition](lib/domain/imposition.dart) slot is padding or unused paper.
  Faces are indexed from zero and ordered from the top left, row by row.
- [The PDF writer](lib/data/pdf_booklet.dart) is shared by previews and exports.
  Keep the original instructions and resource references intact. Never build a
  printed page from the preview bitmap.
- [The worker](tool/worker.dart) owns source PDFs by ID until removal or closure.
  Keep resource references scoped to their source document. Test both sides of
  trimmed sheets, reading spreads, signature boundaries and manual ZIP passes.
- Only valid print preferences may persist. Never include a file name, document
  identifier, page range or PDF data in browser storage.
- [The example](tool/example.dart) is generated locally. Update the README screenshot
  after visible changes. Keep the test sheet independent of the selected PDF.

Set `BOOKLET_OUTPUT` to an existing directory to keep the PDF and ZIP downloads from the browser test.
