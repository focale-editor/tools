import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:focale_booklet/data/print_metadata.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/domain/selection.dart';
import 'package:pdfcore/pdfcore.dart';

/// Millimetres to PDF user space, at 72 points per inch.
const double _points = 72 / 25.4;

/// Emits decimal PDF tokens even for extremely small scaling factors.
String _number(num value) => value.toStringAsFixed(8);

/// A printable source retained by the worker across preview requests.
final class PdfBooklet {
  /// Source objects include the original compressed font and image streams.
  final PdfDocument source;

  /// Resolve the page tree only once per file.
  final List<PdfPage> pages;

  /// Opens a bounded, unencrypted PDF with at least one page.
  PdfBooklet(this.source) : pages = source.pages {
    if (source.security != null || pages.isEmpty || pages.length > maxPages) {
      throw const FormatException('Expected an unencrypted PDF with printable pages.');
    }
  }

  /// Reads the submitted bytes without repairing malformed cross references.
  factory PdfBooklet.open(Uint8List bytes) => PdfBooklet(
    const PdfCodec(
      limits: PdfLimits(maxFileBytes: maxBytes, maxPages: maxPages),
    ).decode(bytes),
  );

  /// Warn when content outside the page streams may have a visible appearance.
  /// Links are common and print nothing of their own.
  bool get hasAnnotations => pages.any((page) {
    final PdfValue entries = source.resolve(page.dictionary['Annots'] ?? const PdfNull());
    if (entries is! PdfArray) return false;
    return entries.values.any((entry) {
      final PdfValue annotation = source.resolve(entry);
      if (annotation is! PdfDictionary) return false;
      final PdfValue subtype = source.resolve(annotation['Subtype'] ?? const PdfNull());
      return subtype is! PdfName || subtype.value != 'Link';
    });
  });

  /// Encodes the selected print pass or just one of its sides for the preview.
  Uint8List export(Layout layout, {Output output = Output.duplex, int? preview}) {
    return Book.assemble({0: this}, [(id: 0, range: '')]).export(layout, output: output, preview: preview);
  }
}

/// One printable position, retaining its original PDF object namespace.
typedef _Original = ({PdfDocument source, PdfPage page});

/// A selection from several PDFs, assembled without copying their objects.
final class Book {
  /// Ordered positions, including any explicitly inserted blanks.
  final List<_Original?> _pages;

  /// Only a single input can unambiguously describe the complete book.
  final PdfDocument? _original;

  /// Creates a checked book with at least one source page.
  Book._(this._pages, this._original);

  /// Read optional metadata once per download, never for a preview.
  PrintMetadata? get _metadata => _original == null ? null : printMetadata(_original);

  /// Resolves each section independently, allowing repeated pages and blank inserts.
  factory Book.assemble(Map<int, PdfBooklet> sources, List<Section> sections) {
    final List<_Original?> pages = [];
    for (final Section part in sections) {
      final PdfBooklet pdf = sources[part.id] ?? (throw const FormatException('Unknown document.'));
      for (final int? n in selectPages(part.range, pdf.pages.length)) {
        if (pages.length >= maxPages) throw const FormatException('Too many pages.');
        pages.add(n == null ? null : (source: pdf.source, page: pdf.pages[n - 1]));
      }
    }
    if (pages.every((p) => p == null)) throw const FormatException('No source pages.');
    return Book._(pages, sections.length == 1 ? sources[sections.single.id]?.source : null);
  }

  /// Writes the same vector instructions for a print pass or its preview.
  Uint8List export(Layout layout, {Output output = Output.duplex, int? preview, bool reading = false}) {
    final List<Face> faces = reading
        ? readingOrder(_pages.length, layout)
        : layout.faces(_pages.length, output: output);
    if (faces.isEmpty) throw const FormatException('Empty pass.');
    final _SheetWriter writer = _SheetWriter(this, layout, reading: reading);
    if (preview != null) return writer.write([faces[preview]]);
    return writer.write(faces, metadata: reading ? null : _metadata);
  }

  /// Generates one row of up to four source thumbnails in a single render.
  Uint8List thumbnails(int start) {
    final List<Cell> row = [
      for (int i = 0; i < 4; i++)
        (
          number: start + i < _pages.length ? start + i + 1 : null,
          signature: 1,
          depth: 0,
          inverted: false,
          unused: start + i >= _pages.length,
        ),
    ];
    return _SheetWriter(this, const Layout(margin: 3), thumbnails: true).write([Face(row)]);
  }

  /// Groups complete signatures into bounded, separately printable PDFs.
  Uint8List archive(Layout layout, {required bool manual}) {
    final Archive result = Archive();
    final PrintMetadata? metadata = _metadata;
    int total = 0;
    for (final Output pass in manual && !layout.zine ? [Output.fronts, Output.backs] : [Output.duplex]) {
      final Map<int, List<Face>> grouped = {};
      for (final Face face in layout.copyWith(split: true).faces(_pages.length, output: pass)) {
        (grouped[face.signature] ??= []).add(face);
      }
      for (final MapEntry<int, List<Face>> entry in grouped.entries) {
        final String suffix = switch (pass) {
          .duplex => '',
          .fronts => '-1-fronts',
          .backs => '-2-backs',
        };
        final String name = "signature-${entry.key.toString().padLeft(3, '0')}$suffix.pdf";
        final Uint8List data = _SheetWriter(this, layout).write(entry.value, metadata: metadata);
        total += data.length;
        if (total > const PdfLimits().maxFileBytes) throw const FormatException('Archive exceeds budget.');
        result.addFile(ArchiveFile.bytes(name, data)..compression = CompressionType.none);
      }
    }
    return ZipEncoder().encodeBytes(result);
  }
}

/// Physical extent of a visible page in original, unrotated coordinates.
typedef _Box = ({double x, double y, double right, double top});

/// Composes original content as isolated forms and collects only reachable resources.
final class _SheetWriter {
  /// Original PDF and resolved page order.
  final Book input;

  /// Reading spreads have one pair and no printer furniture.
  final bool reading;

  /// Contact sheets always show the unadjusted original pages.
  final bool thumbnails;

  /// Paper settings for all generated pages.
  final Layout layout;

  /// Output object space, separate from the input.
  final Map<PdfReference, PdfValue> _objects = {};

  /// Shared fonts, images and other indirect objects are copied only once.
  final Map<(PdfDocument, PdfReference), PdfReference> _imported = {};

  /// Cumulative form bytes, including aliased streams used by multiple pages.
  int _contentBytes = 0;

  /// Bound aggregate allocations before constructing the final PDF graph.
  void _charge(int length) {
    _contentBytes += length;
    if (_contentBytes > const PdfLimits().maxFileBytes) {
      throw const FormatException('Booklet content is too large.');
    }
  }

  /// Current namespace when walking references from the placed page.
  late PdfDocument _source;

  /// Cached forms for repeated source pages.
  final Map<PdfPage, PdfReference> _forms = {};

  /// Standard font for optional page numbers.
  late final PdfReference _font = _add(
    PdfDictionary(
      values: {
        'Type': PdfName(value: 'Font'),
        'Subtype': PdfName(value: 'Type1'),
        'BaseFont': PdfName(value: 'Helvetica'),
      },
    ),
  );

  /// Number of displayed page columns.
  late int _columns;

  /// Number of displayed rows.
  int get _rows => thumbnails || reading ? 1 : layout.mode.rows;

  /// Printed dimensions of each cell.
  double get _cellWidth => layout.pageWidth * _points;

  /// Printed height of each cell.
  double get _cellHeight => layout.pageHeight * _points;

  /// Landscape width in points.
  double get _width => _cellWidth * _columns;

  /// Landscape height in points.
  double get _height => _cellHeight * _rows;

  /// Creates a writer for one preview or download.
  _SheetWriter(this.input, this.layout, {this.reading = false, this.thumbnails = false});

  /// Allocates a contiguous number, reserving it before following reference cycles.
  PdfReference _add(PdfValue value) {
    if (_objects.length + 1 >= const PdfLimits().maxObjects) throw const FormatException('Too many PDF objects.');
    final PdfReference ref = PdfReference(objectNumber: _objects.length + 1);
    _objects[ref] = value;
    return ref;
  }

  /// Copies a resource graph without importing unrelated pages or document actions.
  PdfValue _copy(PdfValue value, [int depth = 0]) {
    if (depth > _source.limits.maxDepth) throw const FormatException('Excessive resource depth.');
    switch (value) {
      case PdfReference():
        if (_imported[(_source, value)] case final PdfReference ref) return ref;
        final PdfValue? original = _source.objects[value];
        if (original == null) return const PdfNull();
        final PdfReference ref = _imported[(_source, value)] = _add(const PdfNull());
        _objects[ref] = _copy(original, depth + 1);
        return ref;
      case PdfArray():
        return PdfArray(values: value.values.map((child) => _copy(child, depth + 1)));
      case PdfDictionary():
        return PdfDictionary(values: value.values.map((key, child) => MapEntry(key, _copy(child, depth + 1))));
      case PdfStream():
        return PdfStream(dictionary: _copy(value.dictionary, depth + 1) as PdfDictionary, data: value.data);
      default:
        return value;
    }
  }

  /// Writes a new catalog and page tree, keeping print colours and layer defaults.
  Uint8List write(List<Face> faces, {PrintMetadata? metadata}) {
    final Set<PdfDocument> originals = {
      for (final _Original? original in input._pages)
        if (original != null) original.source,
    };
    _source = originals.first;
    final PdfReference tree = _add(const PdfNull());
    final List<PdfReference> kids = [for (final Face face in faces) _sheet(face, tree)];
    _objects[tree] = PdfDictionary(
      values: {
        'Type': PdfName(value: 'Pages'),
        'Kids': PdfArray(values: kids),
        'Count': PdfNumber(value: kids.length),
      },
    );
    final PdfReference catalog = _add(
      PdfDictionary(
        values: {
          'Type': PdfName(value: 'Catalog'),
          'Pages': tree,
          if (metadata?.xmp case final PdfStream xmp) 'Metadata': _add(xmp),
          if (originals.length == 1)
            for (final String key in ['OutputIntents', 'OCProperties'])
              if (_source.catalog[key] case final PdfValue item) key: _copy(item),
          'ViewerPreferences': PdfDictionary(values: {'PrintScaling': PdfName(value: 'None')}),
        },
      ),
    );
    final PdfDictionary trailer = PdfDictionary(
      values: {'Root': catalog, if (metadata != null) 'Info': _add(metadata.info)},
    );
    return const PdfCodec().encode(
      PdfDocument(
        version: originals.any((doc) => doc.version == '2.0') ? '2.0' : '1.7',
        objects: _objects,
        trailer: trailer,
      ),
    );
  }

  /// Draws row-major slots and printer guides in physical sheet space.
  PdfReference _sheet(Face face, PdfReference parent) {
    _columns = face.cells.length ~/ _rows;
    final StringBuffer commands = StringBuffer();
    final Map<String, PdfReference> forms = {};
    if (layout.rotate && face.back) commands.writeln('-1 0 0 -1 ${_number(_width)} ${_number(_height)} cm');
    for (final (int i, Cell cell) in face.cells.indexed) {
      final int? number = cell.number;
      if (number == null) continue;
      final _Original? original = input._pages[number - 1];
      if (original == null) continue;
      _source = original.source;
      final String name = i == 0
          ? 'L'
          : i == 1
          ? 'R'
          : 'P$i';
      final double left = i % _columns * _cellWidth;
      final double bottom = (_rows - 1 - i ~/ _columns) * _cellHeight;
      // Clip zoomed or shifted pages independently. The top of a slit zine
      // is folded over, so the entire cell including its folio is inverted.
      commands.writeln('q ${_number(left)} ${_number(bottom)} ${_number(_cellWidth)} ${_number(_cellHeight)} re W n');
      if (cell.inverted) {
        commands.writeln('-1 0 0 -1 ${_number(left * 2 + _cellWidth)} ${_number(bottom * 2 + _cellHeight)} cm');
      }
      final bool right = number.isOdd != layout.rightBound;
      forms[name] = _place(original.page, name, left, bottom, right, cell.depth, commands);
      if (layout.numbered) {
        final double size = math.min(10, _cellWidth / 9);
        final double x = left + (right ? _cellWidth - size * (1 + 0.56 * number.toString().length) : size);
        final double y = bottom + size * 0.55;
        commands.writeln('BT /N ${_number(size)} Tf ${_number(x)} ${_number(y)} Td ($number) Tj ET');
      }
      commands.writeln('Q');
    }
    if (!reading && !thumbnails) _guides(commands, face);
    return _add(
      PdfDictionary(
        values: {
          'Type': PdfName(value: 'Page'),
          'Parent': parent,
          'MediaBox': _array([0, 0, _width, _height]),
          'Resources': PdfDictionary(
            values: {
              'XObject': PdfDictionary(values: forms),
              if (layout.numbered) 'Font': PdfDictionary(values: {'N': _font}),
            },
          ),
          'Contents': _add(PdfStream(dictionary: PdfDictionary(), data: ascii.encode(commands.toString()))),
        },
      ),
    );
  }

  /// Fold ticks and stitching marks repeat on each strip. A zine needs one
  /// slit along the middle half, never a full horizontal cut.
  void _guides(StringBuffer commands, Face face) {
    if (!layout.marks && (layout.holes == 0 || layout.zine)) return;
    commands.writeln('q 0.4 G 0.5 w');
    final double tick = math.min(10, _cellHeight / 8);
    void line(double x, double y, double dx, double dy) {
      commands.writeln('${_number(x)} ${_number(y)} m ${_number(x + dx)} ${_number(y + dy)} l S');
    }

    for (int row = 0; row < _rows; row++) {
      final double base = row * _cellHeight;
      for (int col = 1; col < _columns; col++) {
        final double x = col * _cellWidth;
        final int index = (_rows - 1 - row) * _columns + col;
        if (!layout.zine && col.isOdd && face.cells[index].unused) continue;
        if (layout.marks) {
          line(x, base, 0, tick);
          line(x, base + _cellHeight, 0, -tick);
        }
        if (!layout.zine && col.isOdd) {
          for (int i = 1; i <= layout.holes; i++) {
            final double y = base + i * _cellHeight / (layout.holes + 1);
            line(x - 2, y, 4, 0);
            line(x, y - 2, 0, 4);
          }
        }
      }
    }
    if (layout.marks && _rows > 1) {
      line(0, _cellHeight, tick, 0);
      line(_width, _cellHeight, -tick, 0);
      if (layout.zine) {
        commands.writeln('[3 3] 0 d');
        line(_cellWidth, _cellHeight, _cellWidth * 2, 0);
      }
    }
    commands.writeln('Q');
  }

  /// Constructs a direct PDF array for a page or clipping box.
  PdfArray _array(List<num> numbers) => PdfArray(values: numbers.map((n) => PdfNumber(value: n)));

  /// Normalizes opposite corners, including boxes with negative origins.
  _Box _box(PdfValue? value) {
    if (_source.resolve(value ?? const PdfNull()) case PdfArray(:final values) when values.length == 4) {
      final List<double> c = [for (final PdfValue v in values) (_source.resolve(v) as PdfNumber).value.toDouble()];
      return (x: math.min(c[0], c[2]), y: math.min(c[1], c[3]), right: math.max(c[0], c[2]), top: math.max(c[1], c[3]));
    }
    throw const FormatException('Invalid page box.');
  }

  /// Fits the rotated crop box into its slot without stretching the page.
  PdfReference _place(
    PdfPage page,
    String name,
    double left,
    double bottom,
    bool onRight,
    int depth,
    StringBuffer commands,
  ) {
    final PdfDictionary attributes = page.inherited;
    final _Box media = _box(attributes['MediaBox']);
    final _Box crop = attributes['CropBox'] == null ? media : _box(attributes['CropBox']);
    final double x = math.max(media.x, crop.x);
    final double y = math.max(media.y, crop.y);
    final double right = math.min(media.right, crop.right);
    final double top = math.min(media.top, crop.top);
    final double w = right - x;
    final double h = top - y;
    if (w < 0.01 || h < 0.01 || w > 1000000 || h > 1000000) throw const FormatException('Invalid crop box.');
    final int angle =
        ((_source.resolve(attributes['Rotate'] ?? PdfNumber(value: 0)) as PdfNumber).integer + layout.rotation) % 360;
    final double width = angle % 180 == 0 ? w : h;
    final double height = angle % 180 == 0 ? h : w;
    final double margin = layout.margin * _points;
    final double inside = layout.inside * _points;
    final double inset = onRight ? inside : margin;
    final double usable = _cellWidth - inside - margin;
    final double s = math.min(usable / width, (_cellHeight - 2 * margin) / height) * layout.scale / 100;
    final double shift = (onRight ? -1 : 1) * depth * layout.creep / 1000;
    final double dx = left + inset + (usable - width * s) / 2 + (layout.offsetX + shift) * _points;
    final double dy = bottom + (_cellHeight - height * s) / 2 - layout.offsetY * _points;
    // PDF rotation is clockwise, with the origin at the lower left.
    final List<num> matrix = switch (angle) {
      0 => [s, 0, 0, s, dx - x * s, dy - y * s],
      90 => [0, -s, s, 0, dx - y * s, dy + right * s],
      180 => [-s, 0, 0, -s, dx + right * s, dy + top * s],
      270 => [0, s, -s, 0, dx + top * s, dy - x * s],
      _ => throw const FormatException('Unsupported page rotation.'),
    };
    commands.writeln('q ${matrix.map(_number).join(' ')} cm /$name Do Q');
    return _forms[page] ??= _form(page, _array([x, y, right, top]));
  }

  /// Reuses encoded drawing commands and local resources across placements.
  PdfReference _form(PdfPage page, PdfArray crop) {
    final PdfDictionary attributes = page.inherited;
    final PdfDictionary form = PdfDictionary(
      values: {
        'Type': PdfName(value: 'XObject'),
        'Subtype': PdfName(value: 'Form'),
        'BBox': crop,
        'Resources': _copy(attributes['Resources'] ?? PdfDictionary()),
        if (page.dictionary['Group'] case final PdfValue group) 'Group': _copy(group),
      },
    );
    // Keep an existing encoded stream intact. Multiple streams may split a
    // token across their boundary and must be concatenated before wrapping.
    final PdfValue contents = _source.resolve(page.dictionary['Contents'] ?? const PdfNull());
    if (contents is PdfStream && contents.dictionary['F'] == null) {
      _charge(contents.data.length);
      return _add(
        PdfStream(
          dictionary: form.copyWith(
            values: {
              for (final String key in ['Filter', 'DecodeParms'])
                if (contents.dictionary[key] case final PdfValue value) key: _copy(value),
            },
          ),
          data: contents.data,
        ),
      );
    }
    final Uint8List bytes = _source.pageContent(page);
    _charge(bytes.length);
    return _add(PdfStreams.encode(bytes: bytes, dictionary: form));
  }
}
