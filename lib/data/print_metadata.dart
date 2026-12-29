import 'dart:convert';
import 'dart:typed_data';

import 'package:pdfcore/pdfcore.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

/// Descriptive metadata shared by all print passes in one export.
typedef PrintMetadata = ({PdfDictionary info, PdfStream? xmp});

/// Identifies the application that generated the imposed document.
const String _producer = 'Focale Booklet';

/// Maps PDF information entries to their corresponding XMP properties.
const Map<String, String> _fields = {
  'Title': 'dc:title',
  'Author': 'dc:creator',
  'Subject': 'dc:description',
  'Keywords': 'pdf:Keywords',
  'Copyright': 'dc:rights',
};

/// Builds fresh document properties without carrying over the original file ID,
/// editing history, page count or conformance claims.
PrintMetadata printMetadata(PdfDocument source) {
  final DateTime now = DateTime.now().toUtc();
  final String iso = now.toIso8601String();
  final String digits = iso.substring(0, 19).replaceAll(RegExp('[-T:]'), '');
  final PdfString date = PdfString(bytes: ascii.encode('D:${digits}Z'));
  final PdfString tool = PdfString(bytes: ascii.encode(_producer));
  final Map<String, PdfValue> info = {'Producer': tool, 'Creator': tool, 'CreationDate': date, 'ModDate': date};
  final PdfValue original = _resolve(source, source.trailer['Info']);
  final Map<String, List<_Text>> properties = _readXmp(source);
  for (final MapEntry<String, String> field in _fields.entries) {
    final PdfValue value = _resolve(source, original is PdfDictionary ? original[field.key] : null);
    if (value is PdfString && value.bytes.isNotEmpty) {
      info[field.key] = value;
      continue;
    }
    // Readers that only inspect Info should still show XMP-only credits.
    final List<_Text>? items = properties[field.value] ?? (field.key == 'Keywords' ? properties['dc:subject'] : null);
    if (items == null || items.isEmpty) continue;
    final String text = switch (field.key) {
      'Author' || 'Keywords' => items.map((item) => item.text).join(', '),
      _ => (items.where((item) => item.language == 'x-default').firstOrNull ?? items.first).text,
    };
    info[field.key] = PdfString.text(text: text);
  }
  return (info: PdfDictionary(values: info), xmp: properties.isEmpty ? null : _writeXmp(properties, iso));
}

/// A broken reference in an optional property does not invalidate the pages.
PdfValue _resolve(PdfDocument source, PdfValue? value) {
  try {
    return source.resolve(value ?? const PdfNull());
  } on FormatException {
    return const PdfNull();
  }
}

/// One plain value or translated entry of an XMP property.
typedef _Text = ({String text, String? language});

/// XMP namespace URIs are stable across different producers' prefix choices.
const Map<String, String> _namespaces = {
  'x': 'adobe:ns:meta/',
  'rdf': 'http://www.w3.org/1999/02/22-rdf-syntax-ns#',
  'dc': 'http://purl.org/dc/elements/1.1/',
  'pdf': 'http://ns.adobe.com/pdf/1.3/',
  'xmp': 'http://ns.adobe.com/xap/1.0/',
  'xmpRights': 'http://ns.adobe.com/xap/1.0/rights/',
  'cc': 'http://creativecommons.org/ns#',
};

/// Supported properties and their RDF containers. A null container means a scalar.
const Map<String, String?> _properties = {
  'dc:title': 'rdf:Alt',
  'dc:description': 'rdf:Alt',
  'dc:creator': 'rdf:Seq',
  'dc:publisher': 'rdf:Bag',
  'dc:subject': 'rdf:Bag',
  'dc:language': 'rdf:Bag',
  'dc:rights': 'rdf:Alt',
  'pdf:Keywords': null,
  'xmpRights:Marked': null,
  'xmpRights:Owner': 'rdf:Bag',
  'xmpRights:UsageTerms': 'rdf:Alt',
  'xmpRights:WebStatement': null,
  'cc:license': null,
};

/// Resolves only direct document properties. Embedded resources may describe
/// different works and must not supply the booklet's title or author.
Map<String, List<_Text>> _readXmp(PdfDocument source) {
  final PdfValue packet = _resolve(source, source.catalog['Metadata']);
  const int limit = 4 * 1024 * 1024;
  if (packet is! PdfStream || packet.data.length > limit) return {};
  try {
    final Uint8List bytes = PdfFilters.decode(
      packet,
      limits: const PdfLimits(maxStreamBytes: limit),
      resolve: source.resolve,
    );
    final Iterable<XmlEvent> events = parseEvents(
      utf8.decode(bytes).trim(),
      validateDocument: true,
      validateNesting: true,
      withNamespace: true,
    );
    final List<XmlEvent> bounded = [];
    int depth = 0;
    for (final XmlEvent event in events) {
      if (event is XmlStartElementEvent && !event.isSelfClosing) depth++;
      if (event is XmlEndElementEvent) depth--;
      if (event is XmlDoctypeEvent || depth > 64 || bounded.length >= 65536) return {};
      bounded.add(event);
    }
    final XmlElement root = XmlDocument(const XmlNodeDecoder().convert(bounded)).rootElement;
    final String rdf = _namespaces['rdf']!;
    final XmlElement? graph = root.localName == 'RDF' && root.namespaceUri == rdf
        ? root
        : root.getElement('RDF', namespaceUri: rdf);
    if (graph == null) return {};
    return _descriptions(graph, rdf);
  } on XmlException {
    return {};
  } on FormatException {
    return {};
  }
}

/// Merges only the descriptions of the main RDF subject.
Map<String, List<_Text>> _descriptions(XmlElement graph, String rdf) {
  final Map<String, List<_Text>> result = {};
  String? subject;
  for (final XmlElement description in graph.findElements('Description', namespaceUri: rdf)) {
    final String about = description.getAttribute('about', namespaceUri: rdf) ?? '';
    subject ??= about;
    if (about != subject && about.isNotEmpty) continue;
    for (final String key in _properties.keys) {
      final XmlName name = XmlName.parse(key, namespaceUris: _namespaces);
      final String? attribute = description.getAttribute(name.local, namespaceUri: name.namespaceUri);
      final XmlElement? property = description.getElement(name.local, namespaceUri: name.namespaceUri);
      if (property == null) {
        if (attribute != null && attribute.isNotEmpty) result[key] = [(text: attribute, language: null)];
        continue;
      }
      final XmlElement? list = property.childElements.firstOrNull;
      final Iterable<XmlElement> entries = list == null ? [property] : list.findElements('li', namespaceUri: rdf);
      final List<_Text> items = [];
      for (final XmlElement item in entries) {
        if (item.childElements.isNotEmpty) continue;
        final String text = item.getAttribute('resource', namespaceUri: rdf) ?? item.innerText;
        if (text.isNotEmpty) items.add((text: text, language: item.getAttribute('xml:lang')));
      }
      if (items.isNotEmpty) result[key] = items;
    }
  }
  return result;
}

/// Rebuilds the packet from selected values so obsolete technical data and
/// unrelated document history cannot survive in another namespace.
PdfStream _writeXmp(Map<String, List<_Text>> properties, String date) {
  final XmlNodeBuilder builder = XmlNodeBuilder();
  builder.processing('xpacket', 'begin="\uFEFF" id="W5M0MpCehiHzreSzNTczkc9d"');
  builder.element(
    'x:xmpmeta',
    namespaceUris: _namespaces,
    nest: () {
      builder.element(
        'rdf:RDF',
        nest: () {
          builder.element(
            'rdf:Description',
            attributes: {
              'rdf:about': '',
              'pdf:Producer': _producer,
              'xmp:CreatorTool': _producer,
              'xmp:CreateDate': date,
              'xmp:ModifyDate': date,
              'xmp:MetadataDate': date,
            },
            nest: () => properties.forEach((key, items) => _writeProperty(builder, key, items)),
          );
        },
      );
    },
  );
  builder.processing('xpacket', 'end="w"');
  return PdfStreams.encode(
    bytes: utf8.encode(builder.buildDocument().toXmlString()),
    compress: false,
    dictionary: PdfDictionary(
      values: {
        'Type': PdfName(value: 'Metadata'),
        'Subtype': PdfName(value: 'XML'),
      },
    ),
  );
}

/// Writes a scalar, a rights URI, or an ordered, unordered or localized list.
void _writeProperty(XmlNodeBuilder builder, String key, List<_Text> items) {
  final String? container = _properties[key];
  if (key == 'cc:license' || key == 'xmpRights:WebStatement') {
    builder.element(key, attributes: {'rdf:resource': items.first.text});
  } else if (container == null) {
    builder.element(key, nest: items.first.text);
  } else {
    builder.element(
      key,
      nest: () {
        builder.element(
          container,
          nest: () {
            for (final _Text item in items) {
              builder.element(
                'rdf:li',
                attributes: {if (container == 'rdf:Alt') 'xml:lang': item.language ?? 'x-default'},
                nest: item.text,
              );
            }
          },
        );
      },
    );
  }
}
