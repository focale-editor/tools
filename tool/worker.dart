import 'dart:js_interop';
import 'dart:typed_data';

import 'package:focale_booklet/data/pdf_booklet.dart';
import 'package:focale_booklet/data/proof.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/domain/selection.dart';
import 'package:web/web.dart' as web;

/// Holds the parsed source PDFs until their removal or worker termination.
void main() {
  final web.DedicatedWorkerGlobalScope scope = globalContext as web.DedicatedWorkerGlobalScope;
  final Map<int, PdfBooklet> documents = {};
  scope.onmessage = ((web.MessageEvent event) {
    final List<Object?> args = event.data.dartify() as List<Object?>;
    final int id = args.first as int;
    try {
      switch (args[1]) {
        case 'open':
          final PdfBooklet pdf = PdfBooklet.open(args[3] as Uint8List);
          final bool annotations = pdf.hasAnnotations;
          documents[args[2] as int] = pdf;
          scope.postMessage([id, pdf.pages.length, annotations].jsify());
          return;
        case 'discard':
          documents.remove(args[2]);
          return;
      }
      final Uint8List bytes = _render(args, documents);
      scope.postMessage([id.toJS, bytes.toJS].toJS, [bytes.buffer.toJS].toJS);
    } on Object {
      scope.postMessage([id].jsify());
    }
  }).toJS;
}

/// Resolves all selections on the worker side so only metadata reaches Flutter.
Uint8List _render(List<Object?> args, Map<int, PdfBooklet> documents) {
  if (args[1] == 'thumbnails') {
    return Book.assemble(documents, [(id: args[2] as int, range: '')]).thumbnails(args[3] as int);
  }
  final Layout layout = Layout.fromMap(args[2] as Map<Object?, Object?>);
  final Output pass = Output.values.byName(args[3] as String);
  final int? index = args[4] as int?;
  if (args[1] == 'proof') {
    final PdfBooklet sample = PdfBooklet(proof(layout.proofPages));
    return sample.export(layout.copyWith(signature: 0, split: false, numbered: false), output: pass, preview: index);
  }
  final List<Section> sections = [
    for (final List<Object?> row in (args[5] as List).cast<List<Object?>>())
      (id: row.first as int, range: row.last as String),
  ];
  final Book book = Book.assemble(documents, sections);
  if (args[1] == 'zip') return book.archive(layout, manual: args[6] as bool);
  return book.export(layout, output: pass, preview: index, reading: args[1] == 'read');
}
