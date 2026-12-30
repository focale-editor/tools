import 'dart:convert';
import 'dart:typed_data';

import 'package:animcodec/animcodec.dart' as anim;
import 'package:archive/archive.dart';
import 'package:focale_convert/conversion/documents.dart';
import 'package:focale_convert/conversion/encoding.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:focale_convert/conversion/projects.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:pdfcore/pdfcore.dart';
import 'package:psdkit/psdkit.dart';
import 'package:test/test.dart';
import 'package:xcfkit/xcfkit_compression.dart';

/// Two opaque colours and real transparency reveal channel swaps and dropped alpha.
img.Image _sample() => img.Image(width: 16, height: 12)
  ..setPixelRgba(0, 0, 255, 0, 0, 255)
  ..setPixelRgba(1, 0, 0, 0, 255, 255);

void main() {
  for (final OutputFormat output in OutputFormat.values.where((format) => format.portable)) {
    test('a ${output.label} file carries the expected colours and dimensions', () {
      final img.Image image = _sample();
      final Uint8List bytes = encodePortable(image, output);
      final img.Image decoded = switch (output) {
        .xcf => decodeXcf(bytes),
        .focale => decodeProject(bytes),
        .exr => img.decodeOpenExr(bytes),
        .apng => img.decodePng(bytes),
        _ => decodePortable(bytes),
      };
      expect((decoded.width, decoded.height), (16, 12));
      expect(decoded.bytes.take(8), image.bytes.take(8));
      expect(decoded.bytes.last, 0);
      if (output == .psd || output == .psb) {
        final PsdDocument document = readPhotoshop(bytes);
        expect(document.version.name, output.name);
        expect(PsdPixels.decodeLayer(document, document.layers.single).bytes, image.bytes);
      }
    });
  }
  test('compressed XCF opens without changing SVGZ detection', () {
    final Uint8List file = encodePortable(_sample(), .xcf);
    for (final XcfEnvelope envelope in XcfEnvelope.values) {
      final Uint8List bytes = XcfWrappedCodec.wrap(file, envelope: envelope);
      expect(decodeXcf(bytes).bytes, _sample().bytes);
      if (envelope == .gzip) {
        expect(isXcf(bytes, 'logo.svgz'), isFalse);
        expect(isXcf(bytes, 'logo.XCF.GZ'), isTrue);
      }
    }
  });
  test('a translated and masked layer uses the project stacking order', () {
    final img.Image background = img.Image(width: 3, height: 1);
    for (int x = 0; x < 3; x++) {
      background.setPixelRgba(x, 0, 0, 0, 255, 255);
    }
    final img.Image top = img.Image(width: 2, height: 1)
      ..setPixelRgba(0, 0, 255, 0, 0, 255)
      ..setPixelRgba(1, 0, 255, 0, 0, 255);
    final img.Image mask = img.Image(width: 2, height: 1)
      ..setPixelRgba(0, 0, 255, 255, 255, 255)
      ..setPixelRgba(1, 0, 0, 0, 0, 255);
    final Archive archive = ZipDecoder().decodeBytes(encodeProject(background));
    final Map<String, dynamic> root = jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content));
    final List layers = root['layers'];
    layers.first['childIds'] = ['top', 'layer'];
    layers.add({
      'id': 'top',
      'kind': 'raster',
      'rasterAssetId': 'foreground',
      'transform': {'translateX': 1},
      'maskId': 'mask',
    });
    archive
      ..addFile(ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(root))))
      ..addFile(ArchiveFile.bytes('raster/foreground.png', img.encodePng(top)))
      ..addFile(ArchiveFile.bytes('masks/mask.png', img.encodePng(mask)));
    final img.Image result = decodeProject(ZipEncoder().encodeBytes(archive));
    expect(result.bytes, [0, 0, 255, 255, 255, 0, 0, 255, 0, 0, 255, 255]);
  });
  test('project conversion never silently uses a thumbnail', () {
    final Archive archive = Archive()..addFile(ArchiveFile.bytes('preview.png', img.encodePng(_sample())));
    expect(() => decodeProject(ZipEncoder().encodeBytes(archive)), throwsFormatException);
  });
  test('native contours stay editable and export as paths', () {
    final Uint8List project = traceProject(_sample(), 240);
    final String svg = utf8.decode(projectSvg(project));
    expect(svg, contains('<path'));
    expect(svg, contains('fill-rule="evenodd"'));
    expect(svg, isNot(contains('image/png')));
    expect(
      () => projectSvg(
        utf8.encode('{"format":"fvector","version":1,"scene":{"width":4,"height":3,"objects":[{"text":"reject"}]}}'),
      ),
      throwsFormatException,
    );
  });
  test('PDF uses a single 96 dpi page and preserves straight RGB and alpha', () {
    final img.Image image = _sample()..setPixelRgba(2, 0, 184, 128, 16, 99);
    final Uint8List bytes = encodePdf(image);
    expect(isPdf(bytes), isTrue);
    expect(isPdf(utf8.encode('%!PS-Adobe')), isFalse);
    final PdfDocument pdf = const PdfCodec().decode(bytes);
    final PdfArray box = pdf.pages.single.inherited['MediaBox'] as PdfArray;
    expect(box.values.cast<PdfNumber>().map((v) => v.value), [0, 0, 12, 9]);
    final PdfEditor editor = PdfEditor(document: pdf);
    final PdfName name =
        editor.pageOperations(pageIndex: 0).singleWhere((op) => op.operator == 'Do').operands.single as PdfName;
    final PdfStream rgb = editor.pageResource(pageIndex: 0, category: 'XObject', name: name.value) as PdfStream;
    final PdfStream mask = pdf.resolve(rgb.dictionary['SMask']!) as PdfStream;
    expect(pdf.decodeStream(rgb).take(9), [255, 0, 0, 0, 0, 255, 184, 128, 16]);
    expect(pdf.decodeStream(mask).take(4), [255, 255, 99, 0]);
  });
  test('PDF strips cover every row in order, including a partial last strip', () {
    final img.Image image = img.Image(width: 1024, height: 1025);
    image.bytes.fillRange(0, image.bytes.length, 255);
    image.setPixelRgba(0, 1024, 12, 34, 56, 78);
    final PdfDocument pdf = const PdfCodec().decode(encodePdf(image));
    final PdfEditor editor = PdfEditor(document: pdf);
    final List<PdfOperation> program = editor.pageOperations(pageIndex: 0);
    expect(program.map((op) => op.operator), ['q', 'cm', 'Do', 'Q', 'q', 'cm', 'Do', 'Q']);
    expect(program[1].operands.cast<PdfNumber>().map((v) => v.value), [768, 0, 0, 768, 0, .75]);
    expect(program[5].operands.cast<PdfNumber>().map((v) => v.value), [768, 0, 0, .75, 0, 0]);
    PdfStream strip(int index) =>
        editor.pageResource(pageIndex: 0, category: 'XObject', name: (program[index].operands.single as PdfName).value)
            as PdfStream;
    expect(strip(2).dictionary['SMask'], isNull);
    final PdfStream last = strip(6);
    expect(last.dictionary.integer('Height'), 1);
    expect(pdf.decodeStream(last).take(3), [12, 34, 56]);
    expect(pdf.decodeStream(pdf.resolve(last.dictionary['SMask']!) as PdfStream).first, 78);
  });
  for (final OutputFormat output in OutputFormat.values.where((format) => format.animation)) {
    test('two frames, their timing and a loop survive export to ${output.name}', () {
      final anim.RasterAnimation sequence = anim.RasterAnimation(
        width: 16,
        height: 12,
        loopCount: 2,
        frames: [
          for (final int n in [1, 2])
            anim.RasterAnimationFrame(
              image: _sample()..setPixelRgba(4, 4, n == 1 ? 255 : 0, 255, 0, 255),
              duration: Duration(milliseconds: n * 100),
            ),
        ],
      );
      final Uint8List original = anim.encodeAnimation(sequence, format: .apng);
      final (Uint8List bytes, int width, int height) = transcodeAnimation(original, output)!;
      final anim.RasterAnimation decoded = anim.decodeAnimation(bytes);
      expect((width, height), (16, 12));
      expect(decoded.loopCount, 2);
      expect(decoded.frames.map((frame) => frame.duration.inMilliseconds), [100, 200]);
      expect(decoded.frames.last.image.bytes, sequence.frames.last.image.bytes);
    });
  }
}
