import 'dart:typed_data';

import 'package:animcodec/animcodec.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:psdkit/psdkit.dart';
import 'package:test/test.dart';

/// A real white pixel is valid unless Photoshop marks it as a placeholder.
Uint8List _photoshop(PsdVersion version, {bool? merged}) {
  final PsdDocument white = PsdDocument(
    version: version,
    width: 1,
    height: 1,
    channels: 3,
    depth: 8,
    colorMode: PsdColorMode.rgb,
    mergedImage: List.generate(3, (_) => Uint8List.fromList([255])),
  );
  if (merged == null) return PsdCodec.encode(white);
  return PsdCodec.encode(
    white.withImageResourceData(
      PsdVersionInfo(version: 1, hasRealMergedData: merged, writerName: 'Test', readerName: 'Test', fileVersion: 1),
    ),
  );
}

void main() {
  for (final PsdVersion version in PsdVersion.values) {
    test('${version.name} rejects placeholder pixels even before inspection', () {
      final Uint8List bytes = _photoshop(version, merged: false);
      expect(() => decodePortable(bytes), throwsFormatException);
      expect(inspectSource(bytes), {SourceFeature.photoshop, SourceFeature.missingComposite});
    });

    test('${version.name} keeps genuine white composites and older files without a flag', () {
      for (final bool? merged in [true, null]) {
        final Uint8List bytes = _photoshop(version, merged: merged);
        expect(inspectSource(bytes), {SourceFeature.photoshop});
        expect(decodePortable(bytes).bytes, [255, 255, 255, 255]);
      }
    });
  }

  final img.Image red = img.Image(width: 1, height: 1)..setPixelRgb(0, 0, 255, 0, 0);
  final img.Image blue = img.Image(width: 1, height: 1)..setPixelRgb(0, 0, 0, 0, 255);

  test('ordinary still images have no loss notices, including single-frame GIFs', () {
    for (final Uint8List bytes in [img.encodePng(red), img.encodeGif(red), img.encodeWebP(red), img.encodeJpg(red)]) {
      expect(inspectSource(bytes), isEmpty);
    }
  });

  for (final AnimationFormat format in AnimationFormat.values) {
    test('detects animation in ${format.name} from the encoded frames', () {
      final RasterAnimation animation = RasterAnimation(
        width: 1,
        height: 1,
        loopCount: 0,
        frames: [
          for (final image in [red, blue])
            RasterAnimationFrame(image: image, duration: const Duration(milliseconds: 100)),
        ],
      );
      expect(inspectSource(encodeAnimation(animation, format: format)), {SourceFeature.animated});
    });
  }

  test('high colour depth and embedded metadata are independent', () {
    img.DecodedImageMetadata metadata(int bits, {Uint8List? xmp}) => img.DecodedImageMetadata(
      width: 5,
      height: 1,
      colorModel: img.DecodedColorModel.rgb,
      bitsPerChannel: bits,
      xmpMetadata: xmp,
    );
    expect(metadataFeatures(null), isEmpty);
    expect(metadataFeatures(metadata(8)), isEmpty);
    expect(metadataFeatures(metadata(16)), {SourceFeature.highDepth});
    expect(metadataFeatures(metadata(8, xmp: Uint8List(20))), {SourceFeature.metadata});
    expect(metadataFeatures(metadata(32, xmp: Uint8List(20))), {SourceFeature.metadata, SourceFeature.highDepth});
  });

  test('actual transparency can be found even at the last pixel', () {
    expect(hasTransparency(red), isFalse);
    final img.Image image = img.Image(width: 2, height: 1)
      ..setPixelRgb(0, 0, 0, 0, 0)
      ..setPixelRgba(1, 0, 0, 0, 0, 254);
    expect(hasTransparency(image), isTrue);
  });
}
