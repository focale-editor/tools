import 'dart:convert';
import 'dart:typed_data';

import 'package:focale_booklet/data/pdf_booklet.dart';
import 'package:focale_booklet/data/proof.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:pdfcore/pdfcore.dart';
import 'package:test/test.dart';

/// Reads the form resources on one output side.
PdfDictionary forms(PdfDocument doc, int side) =>
    doc.dictionary(doc.dictionary(doc.pages[side].inherited['Resources']!)['XObject']!);

/// Decodes the original page drawing instructions from a placed form.
String stream(PdfDocument doc, int side, String key) =>
    ascii.decode(doc.decodeStream(doc.resolve(forms(doc, side)[key]!) as PdfStream));

/// Constructs a PDF number array for box tests.
PdfArray box(List<int> values) => PdfArray(values: values.map((value) => PdfNumber(value: value)));

void main() {
  const PdfCodec codec = PdfCodec();
  test('the test sheet retains searchable text, fonts, and vector paths', () {
    final PdfBooklet doc = PdfBooklet.open(codec.encode(proof()));
    final PdfDocument output = codec.decode(doc.export(const Layout()));
    expect(output.pages, hasLength(2));
    expect(stream(output, 0, 'L'), contains('(4) Tj'));
    expect(stream(output, 0, 'R'), contains('(1) Tj'));
    expect(stream(output, 1, 'L'), contains('(2) Tj'));
    expect(stream(output, 1, 'R'), contains('(3) Tj'));
    final PdfStream form = output.resolve(forms(output, 0)['L']!) as PdfStream;
    final PdfDictionary resources = output.dictionary(form.dictionary['Resources']!);
    expect(output.dictionary(resources['Font']!)['F'], isA<PdfReference>());
    expect(output.objects.values.whereType<PdfDictionary>().where((dict) => dict.name('Type') == 'Font'), hasLength(1));
    expect(stream(output, 0, 'L'), contains('re S'));
    expect((output.pages.first.inherited['MediaBox']! as PdfArray).values.map((v) => (v as PdfNumber).value), [
      0,
      0,
      closeTo(841.89, 0.01),
      closeTo(595.276, 0.01),
    ]);
  });
  test('preview matches actual back, including rotated backs and fold marks', () {
    const Layout layout = Layout(marks: true, rotate: true, paper: .letter);
    final PdfBooklet doc = PdfBooklet(proof());
    final PdfDocument output = codec.decode(doc.export(layout, output: .backs));
    final PdfDocument preview = codec.decode(doc.export(layout, preview: 1));
    expect(output.pages, hasLength(1));
    expect(preview.pageContent(preview.pages.single), output.pageContent(output.pages.single));
    expect(stream(preview, 0, 'L'), stream(output, 0, 'L'));
    final String commands = ascii.decode(output.pageContent(output.pages.single));
    expect(commands, startsWith('-1 0 0 -1 792.'));
    expect(commands, contains('0.5 w'));
  });
  test('a one-page source still prints a blank reverse', () {
    final PdfBooklet doc = PdfBooklet(vectorDocument(['q Q']));
    final PdfDocument output = codec.decode(doc.export(const Layout()));
    expect(forms(output, 0).values.keys, ['R']);
    expect(forms(output, 1).values, isEmpty);
    expect(output.pageContent(output.pages.last), isEmpty);
  });
  test('split stream, shared inherited font and transparency group survive placement', () {
    final PdfDocument doc = proof();
    final PdfPage first = doc.pages.first;
    final PdfReference tree = doc.catalog['Pages'] as PdfReference;
    const PdfReference font = PdfReference(objectNumber: 50);
    const PdfReference extra = PdfReference(objectNumber: 51);
    final PdfDictionary resources = doc.dictionary(first.inherited['Resources']!);
    final PdfDocument modified = doc.copyWith(
      objects: {
        ...doc.objects,
        font: resources,
        tree: doc.dictionary(tree).copyWith(values: {'Resources': font}),
        first.dictionary['Contents'] as PdfReference: PdfStreams.encode(bytes: ascii.encode('BT /F 18 Tf (split')),
        extra: PdfStreams.encode(bytes: ascii.encode(') Tj ET')),
        first.reference!: first.dictionary.copyWith(
          remove: {'Resources'},
          values: {
            'Contents': PdfArray(values: [first.dictionary['Contents']!, extra]),
            'Group': PdfDictionary(values: {'S': PdfName(value: 'Transparency')}),
            'Annots': PdfArray(values: [PdfDictionary()]),
          },
        ),
        doc.pages.last.reference!: doc.pages.last.dictionary.copyWith(remove: {'Resources'}),
      },
    );
    final PdfBooklet source = PdfBooklet(modified);
    expect(source.hasAnnotations, isTrue);
    final PdfDictionary link = PdfDictionary(values: {'Subtype': PdfName(value: 'Link')});
    final PdfDocument linked = doc.copyWith(
      objects: {
        ...doc.objects,
        first.reference!: first.dictionary.copyWith(
          values: {
            'Annots': PdfArray(values: [link]),
          },
        ),
      },
    );
    expect(PdfBooklet(linked).hasAnnotations, isFalse);
    final PdfDocument output = codec.decode(source.export(const Layout()));
    expect(output.pages.first.dictionary['Annots'], isNull);
    expect(stream(output, 0, 'R'), 'BT /F 18 Tf (split) Tj ET');
    final PdfStream left = output.resolve(forms(output, 0)['L']!) as PdfStream;
    final PdfStream right = output.resolve(forms(output, 0)['R']!) as PdfStream;
    expect(left.dictionary['Resources'], right.dictionary['Resources']);
    expect(output.dictionary(right.dictionary['Group']!).name('S'), 'Transparency');
  });
  for (final int rotation in [0, 90, 180, 270, -90]) {
    test('crop offsets and $rotation° rotation stay inside the right half', () {
      final PdfDocument doc = proof();
      final PdfPage first = doc.pages.first;
      final PdfDocument modified = doc.copyWith(
        objects: {
          ...doc.objects,
          first.reference!: first.dictionary.copyWith(
            values: {
              'CropBox': box([17, 35, 117, 235]),
              'Rotate': PdfNumber(value: rotation),
            },
          ),
        },
      );
      final PdfDocument output = codec.decode(
        PdfBooklet(modified).export(const Layout(paper: .custom, customWidth: 400, customHeight: 200, margin: 0)),
      );
      final String program = ascii.decode(output.pageContent(output.pages.first));
      final List<double> m = program.split('q ').last.split(' cm').first.split(' ').map(double.parse).toList();
      final List<double> xs = [];
      final List<double> ys = [];
      for (final int x in [17, 117]) {
        for (final int y in [35, 235]) {
          xs.add((m[0] * x + m[2] * y + m[4]) * 25.4 / 72);
          ys.add((m[1] * x + m[3] * y + m[5]) * 25.4 / 72);
        }
      }
      xs.sort();
      ys.sort();
      final bool landscape = rotation % 180 != 0;
      expect(xs.first, closeTo(landscape ? 200 : 250, 0.001));
      expect(xs.last, closeTo(landscape ? 400 : 350, 0.001));
      expect(ys.first, closeTo(landscape ? 50 : 0, 0.001));
      expect(ys.last, closeTo(landscape ? 150 : 200, 0.001));
    });
  }
  test('empty, damaged and invalid page geometry are rejected', () {
    expect(() => PdfBooklet.open(Uint8List(20)), throwsFormatException);
    expect(() => PdfBooklet(PdfDocument.fromPages(pages: [])), throwsFormatException);
    final PdfDocument doc = proof();
    final PdfPage page = doc.pages.first;
    final PdfDocument invalid = doc.copyWith(
      objects: {
        ...doc.objects,
        page.reference!: page.dictionary.copyWith(
          values: {
            'CropBox': box([0, 0, 0, 0]),
          },
        ),
      },
    );
    expect(() => PdfBooklet(invalid).export(const Layout()), throwsFormatException);
  });
}
