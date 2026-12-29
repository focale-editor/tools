import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:focale_booklet/data/pdf_booklet.dart';
import 'package:focale_booklet/data/proof.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:pdfcore/pdfcore.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

/// Alternate prefixes and multiple languages must survive the round trip.
const String _packet = '''
<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <r:RDF xmlns:r="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
        xmlns:d="http://purl.org/dc/elements/1.1/"
        xmlns:lic="http://ns.adobe.com/xap/1.0/rights/"
        xmlns:p="http://ns.adobe.com/pdf/1.3/"
        xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/">
  <r:Description r:about="" p:Producer="Old tool" pdfaid:part="2" lic:Marked="True">
    <d:title><r:Alt>
      <r:li xml:lang="fr">Étude &amp; essais</r:li>
      <r:li xml:lang="x-default">Study &amp; tests</r:li>
    </r:Alt></d:title>
    <d:creator><r:Seq><r:li>Ana</r:li><r:li>李</r:li></r:Seq></d:creator>
    <d:subject><r:Bag><r:li>Art</r:li><r:li>Été</r:li></r:Bag></d:subject>
    <d:description>Une histoire</d:description>
    <d:rights>© Ana et 李</d:rights>
    <lic:WebStatement r:resource="https://example.org/rights"/>
  </r:Description>
  <r:Description r:about="another-resource" d:title="Unrelated title"/>
 </r:RDF>
</x:xmpmeta>''';

/// Reads the document dictionary the same way a legacy PDF viewer would.
PdfDictionary _info(PdfDocument doc) => doc.dictionary(doc.trailer['Info']!);

/// Reads the decoded XMP packet written into the catalog.
String _xmp(PdfDocument doc) => utf8.decode(doc.decodeStream(doc.resolve(doc.catalog['Metadata']!) as PdfStream));

/// Creates a fully encoded and reopened input, including a compressed packet.
PdfBooklet _input({String? xmp, String? title}) {
  final PdfEditor editor = PdfEditor(document: proof(8));
  if (title != null) {
    final PdfReference ref = editor.addObject(value: PdfString.text(text: title));
    editor.setInformation(
      values: {
        'Title': ref,
        'Subject': PdfString.text(text: 'PDF subject'),
        'Author': PdfString.text(text: 'Joël'),
        'Keywords': PdfString.text(text: 'guide, aquarelle'),
        'Copyright': PdfString.text(text: '© 2025 Joël'),
        'Creator': PdfString.text(text: 'Old tool'),
        'CreationDate': PdfString(bytes: ascii.encode('D:20010101')),
        'Private': PdfString.text(text: 'local draft'),
      },
    );
  }
  if (xmp != null) {
    final PdfReference metadata = editor.addObject(
      value: PdfStreams.encode(
        bytes: utf8.encode(xmp),
        dictionary: PdfDictionary(
          values: {
            'Type': PdfName(value: 'Metadata'),
            'Subtype': PdfName(value: 'XML'),
          },
        ),
      ),
    );
    editor.setCatalogEntries(values: {'Metadata': metadata});
  }
  return PdfBooklet.open(const PdfCodec().encode(editor.document));
}

void main() {
  const PdfCodec codec = PdfCodec();
  test('single-source downloads retain descriptive Info, replacing generation details', () {
    final PdfBooklet pdf = _input(title: 'Étude ⛰');
    for (final Output pass in Output.values) {
      final PdfDocument doc = codec.decode(pdf.export(const Layout(), output: pass));
      final PdfDictionary info = _info(doc);
      expect((info['Title'] as PdfString).text, 'Étude ⛰');
      expect((info['Author'] as PdfString).text, 'Joël');
      expect((info['Subject'] as PdfString).text, 'PDF subject');
      expect((info['Keywords'] as PdfString).text, 'guide, aquarelle');
      expect((info['Copyright'] as PdfString).text, '© 2025 Joël');
      expect((info['Producer'] as PdfString).text, 'Focale Booklet');
      expect((info['Creator'] as PdfString).text, 'Focale Booklet');
      expect((info['CreationDate'] as PdfString).text, matches(RegExp(r'^D:\d{14}Z$')));
      expect((info['ModDate'] as PdfString).text, (info['CreationDate'] as PdfString).text);
      expect(info['Private'], isNull);
      expect(doc.catalog['Metadata'], isNull);
    }
  });

  test('XMP credits, translations and rights remain readable without stale technical claims', () {
    final PdfDocument doc = codec.decode(_input(xmp: _packet).export(const Layout(mode: .zine)));
    final String packet = _xmp(doc);
    final XmlDocument xml = XmlDocument.parse(packet, validateNamespace: true);
    final XmlElement description = xml.findAllElements('rdf:Description').single;
    expect(description.getAttribute('pdf:Producer'), 'Focale Booklet');
    expect(description.getAttribute('xmp:CreatorTool'), 'Focale Booklet');
    expect(DateTime.parse(description.getAttribute('xmp:ModifyDate')!).isUtc, isTrue);
    final Iterable<XmlElement> titles = description.getElement('dc:title')!.findAllElements('rdf:li');
    expect(titles.map((e) => e.innerText), ['Étude & essais', 'Study & tests']);
    expect(titles.map((e) => e.getAttribute('xml:lang')), ['fr', 'x-default']);
    expect(description.getElement('dc:creator')!.findAllElements('rdf:li').map((e) => e.innerText), ['Ana', '李']);
    expect(
      description.getElement('xmpRights:WebStatement')!.getAttribute('rdf:resource'),
      'https://example.org/rights',
    );
    expect(description.getElement('xmpRights:Marked')!.innerText, 'True');
    expect(packet, isNot(contains('pdfaid')));
    expect(packet, isNot(contains('Old tool')));
    final PdfDictionary info = _info(doc);
    expect((info['Title'] as PdfString).text, 'Study & tests');
    expect((info['Author'] as PdfString).text, 'Ana, 李');
    expect((info['Keywords'] as PdfString).text, 'Art, Été');
    expect((info['Subject'] as PdfString).text, 'Une histoire');
    expect((info['Copyright'] as PdfString).text, '© Ana et 李');
  });

  test('every ZIP member has the original credits even after page selection', () {
    final Book book = Book.assemble({1: _input(xmp: _packet)}, [(id: 1, range: '1-6, +2')]);
    final Uint8List bytes = book.archive(const Layout(signature: 1), manual: true);
    final Archive archive = ZipDecoder().decodeBytes(bytes);
    expect(archive, hasLength(4));
    for (final ArchiveFile file in archive) {
      final PdfDocument doc = codec.decode(file.content);
      expect((_info(doc)['Author'] as PdfString).text, 'Ana, 李');
      expect(_xmp(doc), contains('© Ana et 李'));
    }
  });

  test('merged documents and temporary previews do not inherit a file attribution', () {
    final PdfBooklet first = _input(title: 'My book', xmp: _packet);
    final Book merged = Book.assemble({1: first, 2: _input(title: 'Next')}, [(id: 1, range: '1'), (id: 2, range: '1')]);
    for (final Uint8List bytes in [merged.export(const Layout()), first.export(const Layout(), preview: 0)]) {
      final PdfDocument doc = codec.decode(bytes);
      expect(doc.trailer['Info'], isNull);
      expect(doc.catalog['Metadata'], isNull);
    }
  });

  test('bad optional packets never prevent printing or discard valid Info', () {
    for (final String packet in ['<broken', '', '<!DOCTYPE x>$_packet', '<a>' * 70 + '</a>' * 70]) {
      final PdfDocument doc = codec.decode(_input(title: 'Still printable', xmp: packet).export(const Layout()));
      expect(doc.pages, hasLength(4));
      expect((_info(doc)['Title'] as PdfString).text, 'Still printable');
      expect(doc.catalog['Metadata'], isNull);
    }
  });
}
