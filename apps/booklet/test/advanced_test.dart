import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:focale_booklet/data/pdf_booklet.dart';
import 'package:focale_booklet/data/proof.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/domain/selection.dart';
import 'package:pdfcore/pdfcore.dart';
import 'package:test/test.dart';

import 'pdf_test.dart' show forms, stream;

/// Returns the ordered page positions, including padding and unused slots.
List<int?> positions(Iterable<Face> faces) => [
  for (final Face face in faces)
    for (final Cell cell in face.cells) cell.number,
];

/// Reads uncompressed sheet instructions independently of embedded page forms.
String program(PdfDocument doc, int side) => ascii.decode(doc.pageContent(doc.pages[side]));

/// Reads the transformation applied to a particular placed page.
List<double> transform(PdfDocument doc, int side, String name) {
  final String row = program(doc, side).split('\n').singleWhere((s) => s.endsWith('cm /$name Do Q'));
  return row.split(' ').skip(1).take(6).map(double.parse).toList();
}

void main() {
  const PdfCodec codec = PdfCodec();
  test('ranges allow reordering, repetitions and intentional blanks', () {
    expect(selectPages('', 3), [1, 2, 3]);
    expect(selectPages(' 3, 1–2, +2, 1 - 3 ', 3), [3, 1, 2, null, null, 1, 2, 3]);
    for (final String invalid in ['0', '+0', '1-', '3-2', '1-4', '1,,2', '+2-3', '1,+1000', '-2', 'abc']) {
      expect(() => selectPages(invalid, 3), throwsFormatException, reason: invalid);
    }
    expect(() => Book.assemble({1: PdfBooklet(proof())}, [(id: 1, range: '+2')]), throwsFormatException);
  });

  test('four-up uses two portrait rows, eight-up mirrors columns on the back', () {
    const Layout four = Layout(mode: .four);
    expect(four.sheetWidth, 210);
    expect(four.sheetHeight, 297);
    expect(positions(four.faces(8)), [8, 1, 6, 3, 2, 7, 4, 5]);
    const Layout eight = Layout(mode: .eight);
    expect(positions(eight.faces(16)), [16, 1, 14, 3, 12, 5, 10, 7, 4, 13, 2, 15, 8, 9, 6, 11]);
    expect(positions(eight.faces(4)), [
      4,
      1,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      2,
      3,
      null,
      null,
      null,
      null,
    ]);
    expect(positions(eight.copyWith(rightBound: true).faces(16)).take(4), [1, 16, 3, 14]);
    final Layout trimmed = eight.copyWith(holes: 3);
    final PdfDocument print = codec.decode(PdfBooklet(proof()).export(trimmed));
    for (final int i in [0, 1]) {
      expect(trimmed.faces(4)[i].cells.where((c) => c.unused), hasLength(6));
      expect(RegExp(' l S').allMatches(program(print, i)), hasLength(6));
    }
  });

  test('balanced signatures redistribute folded strips before packing each sheet', () {
    const Layout layout = Layout(mode: .eight, signature: 4);
    expect(signatureSizes(36, layout), [4, 4, 1]);
    expect(signatureSizes(36, layout.copyWith(balanced: true)), [3, 3, 3]);
    expect(signatureSizes(39, layout.copyWith(balanced: true)), [4, 3, 3]);
    expect(layout.copyWith(signature: 1).faces(16), hasLength(2));
    expect(layout.copyWith(signature: 1, split: true).faces(16), hasLength(8));
  });

  test('zines have one inverted row, one side per sheet and separate covers', () {
    const Layout layout = Layout(mode: .zine);
    final List<Face> zines = layout.faces(9);
    expect(positions(zines), [5, 4, 3, 2, 6, 7, 8, 1, null, null, null, null, null, null, null, 9]);
    expect(zines.first.cells.map((c) => c.inverted), [true, true, true, true, false, false, false, false]);
    expect(positions(layout.copyWith(rightBound: true).faces(8)), [2, 3, 4, 5, 1, 8, 7, 6]);
    expect(layout.faces(8, output: .backs), isEmpty);
    final List<Face> reading = readingOrder(16, layout);
    expect(reading.map((f) => f.cells.length), [1, 2, 2, 2, 1, 1, 2, 2, 2, 1]);
    expect(positions(reading), List.generate(16, (i) => i + 1));
  });

  test('each folded book has the right pages in both print and reading views', () {
    for (final Imposition mode in Imposition.values) {
      for (final int n in [1, 2, 3, 4, 5, 7, 8, 9, 16, 17, 31, 42, 99, 357, 999, 1000]) {
        for (final bool rtl in [true, false]) {
          final Layout layout = Layout(
            mode: mode,
            signature: n % 7,
            balanced: n.isOdd,
            split: n % 3 == 0,
            rightBound: rtl,
          );
          final List<int> expected = List.generate(n, (i) => i + 1);
          final List<Face> printed = layout.faces(n);
          expect(positions(printed).whereType<int>().toList()..sort(), expected);
          final List<Face> reader = readingOrder(n, layout);
          final List<Cell> read = [for (final Face spread in reader) ...(rtl ? spread.cells.reversed : spread.cells)];
          expect(read.map((cell) => cell.number).whereType<int>(), expected);
          final Map<int?, int> depths = {
            for (final Face side in printed)
              for (final Cell c in side.cells) c.number: c.depth,
          };
          for (final Cell c in read.where((c) => c.number != null)) {
            expect(c.depth, depths[c.number]);
          }
        }
      }
    }
  });

  test('merged files keep independent resources and preserve original thumbnails', () {
    final Map<int, PdfBooklet> docs = {
      for (final int id in [1, 2]) id: PdfBooklet(vectorDocument(['(A$id)', '(B$id)'])),
    };
    final Book book = Book.assemble(docs, [(id: 2, range: '2, +1, 2'), (id: 1, range: '1')]);
    final PdfDocument doc = codec.decode(book.export(const Layout(numbered: true)));
    expect(stream(doc, 0, 'L'), '(A1)');
    expect(stream(doc, 0, 'R'), '(B2)');
    expect(forms(doc, 1)['L'], isNull);
    expect(forms(doc, 1)['R'], forms(doc, 0)['R']);
    expect(program(doc, 1), isNot(contains('(2) Tj')));
    expect(program(doc, 1), contains('(3) Tj'));
    expect(
      doc.objects.values.whereType<PdfDictionary>().where((dict) => dict.name('BaseFont') == 'Helvetica-Bold'),
      hasLength(2),
    );
    final PdfDocument thumbs = codec.decode(Book.assemble(docs, [(id: 2, range: '')]).thumbnails(0));
    expect(stream(thumbs, 0, 'L'), '(A2)');
    expect(stream(thumbs, 0, 'R'), '(B2)');
    expect(forms(thumbs, 0)['P2'], isNull);
  });

  test('creep moves inner pages towards the spine and adjustments clip each page', () {
    final PdfBooklet pdf = PdfBooklet(proof(8));
    PdfDocument render(Layout l) => codec.decode(pdf.export(l));
    final PdfDocument base = render(const Layout());
    final PdfDocument adjusted = render(const Layout(creep: 100, offsetX: 3, offsetY: -2, holes: 4, numbered: true));
    for (final String side in ['L', 'R']) {
      final List<double> normal = transform(base, 2, side);
      final List<double> shifted = transform(adjusted, 2, side);
      expect(shifted[4] - normal[4], closeTo((side == 'L' ? 3.1 : 2.9) * 72 / 25.4, 1e-6));
      expect(shifted[5] - normal[5], closeTo(2 * 72 / 25.4, 1e-6));
    }
    expect(RegExp(' l S').allMatches(program(adjusted, 0)), hasLength(8));
    expect(RegExp('re W n').allMatches(program(adjusted, 0)), hasLength(2));
    final PdfDocument zoomed = render(const Layout(scale: 125));
    expect(transform(zoomed, 0, 'R')[0], closeTo(1.25 * transform(base, 0, 'R')[0], 1e-6));
    final PdfDocument turned = render(const Layout(rotation: 90, independent: true, gutter: 20));
    expect(transform(turned, 0, 'R').take(4), [0, lessThan(0), greaterThan(0), 0]);
    final PdfDocument inset = render(const Layout(independent: true, gutter: 20));
    expect(transform(inset, 0, 'R')[4], greaterThan(transform(base, 0, 'R')[4]));
  });

  test('reader hides printer marks, aligns right binding and displays single covers', () {
    const Layout layout = Layout(signature: 1, rightBound: true, marks: true, holes: 4);
    final Book book = Book.assemble({0: PdfBooklet(proof(8))}, [(id: 0, range: '')]);
    final PdfDocument doc = codec.decode(book.export(layout, reading: true));
    expect(doc.pages, hasLength(5));
    expect(stream(doc, 0, 'L'), contains('(1) Tj'));
    expect(forms(doc, 0)['R'], isNull);
    expect(stream(doc, 2, 'L'), contains('(5) Tj'));
    expect(stream(doc, 2, 'R'), contains('(4) Tj'));
    expect(program(doc, 2), isNot(contains(' l S')));
    final PdfDocument zine = codec.decode(book.export(layout.copyWith(mode: .zine)));
    expect(zine.pages, hasLength(1));
    expect(program(zine, 0), contains('[3 3] 0 d'));
    expect(RegExp('-1 0 0 -1').allMatches(program(zine, 0)), hasLength(4));
  });

  test('signature ZIPs contain complete, independent duplex or manual print passes', () {
    final Book book = Book.assemble({0: PdfBooklet(proof(20))}, [(id: 0, range: '')]);
    const Layout layout = Layout(signature: 2, split: true, mode: .four);
    for (final bool manual in [true, false]) {
      final Uint8List zip = book.archive(layout, manual: manual);
      final Archive archive = ZipDecoder().decodeBytes(zip, verify: true);
      expect(archive, hasLength(manual ? 6 : 3));
      for (final ArchiveFile file in archive) {
        final PdfDocument doc = codec.decode(file.content);
        expect(doc.pages, hasLength(manual ? 1 : 2));
        if (file.name.endsWith('backs.pdf')) continue;
        final int index = int.parse(file.name.substring(10, 13));
        expect(stream(doc, 0, 'R'), contains('(${1 + 8 * (index - 1)}) Tj'));
      }
    }
  });
}
