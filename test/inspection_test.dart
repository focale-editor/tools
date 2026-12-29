import 'dart:typed_data';

import 'package:animcodec/animcodec.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/conversion/photoshop.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:imcodec/imcodec.dart' as img;
import 'package:psdkit/psdkit.dart';
import 'package:test/test.dart';

/// A real white pixel is valid unless Photoshop marks it as a placeholder.
Uint8List _photoshop(
  PsdVersion version, {
  bool? merged,
  bool grayscale = false,
  int width = 1,
  int height = 1,
  List<PsdLayer> layers = const [],
}) {
  final int channels = grayscale ? 1 : 3;
  final PsdDocument white = PsdDocument(
    version: version,
    width: width,
    height: height,
    layers: layers,
    channels: channels,
    depth: 8,
    colorMode: grayscale ? .grayscale : .rgb,
    mergedImage: List.generate(channels, (_) => Uint8List(width * height)..fillRange(0, width * height, 255)),
  );
  if (merged == null) return PsdCodec.encode(white);
  return PsdCodec.encode(
    white.withImageResourceData(
      PsdVersionInfo(version: 1, hasRealMergedData: merged, writerName: 'Test', readerName: 'Test', fileVersion: 1),
    ),
  );
}

/// A single pixel makes layer offsets, channel order and opacity observable.
PsdLayer _pixel({
  int x = 0,
  int y = 0,
  int flags = 0,
  int clipping = 0,
  (int, int, int) rgb = (255, 0, 0),
  PsdLayerEffectType? effect,
  int width = 1,
  int height = 1,
  double size = 1,
  double distance = 0,
  bool overprint = false,
  List<PsdTaggedBlock> blocks = const [],
}) {
  final PsdLayer layer = PsdLayer(
    name: 'Pixel',
    flags: flags,
    clipping: clipping,
    additionalInfo: blocks,
    rectangle: PsdRectangle(top: y, left: x, bottom: y + height, right: x + width),
    channels: [
      for (final (int id, int value) in [(-1, 255), (0, rgb.$1), (1, rgb.$2), (2, rgb.$3)])
        PsdChannel(id: id, data: Uint8List(width * height)..fillRange(0, width * height, value)),
    ],
  );
  if (effect == null) return layer;
  return layer.withEffects(
    PsdLayerEffects.create(
      effects: [
        PsdLayerEffect.create(
          type: effect,
          size: size,
          distance: distance,
          angle: 180,
          useGlobalAngle: false,
          color: const PsdEffectColor(alpha: 255, red: 255, green: 255, blue: 255),
        ).withProperty('overprint', PsBooleanValue(value: overprint)),
      ],
    ),
  );
}

/// A section divider or folder header in the encoded layer stack.
PsdLayer _folder(int kind, {int opacity = 255, int flags = 0, bool passThrough = false}) => PsdLayer(
  name: 'Group',
  rectangle: const PsdRectangle.fromSize(width: 0, height: 0),
  opacity: opacity,
  flags: flags,
  additionalInfo: [
    PsdTaggedBlock(key: 'lsct', data: Uint8List.fromList([0, 0, 0, kind, if (passThrough) ...'8BIMpass'.codeUnits])),
  ],
);

void main() {
  for (final PsdVersion version in PsdVersion.values) {
    test('${version.name} rejects placeholder pixels even before inspection', () {
      final Uint8List bytes = _photoshop(version, merged: false);
      expect(() => decodePortable(bytes), throwsFormatException);
      expect(inspectSource(bytes), {SourceFeature.photoshop, SourceFeature.missingComposite});
    });

    test('${version.name} recomposes a coloured pixel with a white stroke on transparency', () {
      final Uint8List bytes = _photoshop(
        version,
        merged: false,
        width: 5,
        height: 3,
        layers: [
          _pixel(x: 2, y: 1, effect: .stroke),
          _pixel(flags: 2, effect: .dropShadow),
        ],
      );
      expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
      final Uint8List output = decodePortable(bytes).bytes;
      expect(output.sublist(20, 40), [0, 0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 0]);
    });

    test('${version.name} masks grayscale samples using the saved mask extent', () {
      // The uncompressed PSD mask record covers only the second sample.
      final ByteData mask = ByteData(20)
        ..setInt32(4, 1)
        ..setInt32(8, 1)
        ..setInt32(12, 2);
      final PsdLayer layer = PsdLayer(
        name: 'Masked',
        rectangle: const PsdRectangle.fromSize(width: 2, height: 1),
        mask: PsdLayerMask(
          rectangle: const PsdRectangle(top: 0, left: 1, bottom: 1, right: 2),
          defaultColor: 0,
          flags: 0,
          data: mask.buffer.asUint8List(),
        ),
        channels: [
          PsdChannel(id: 0, data: Uint8List.fromList([128, 72])),
          PsdChannel(id: -2, data: Uint8List.fromList([175])),
        ],
      );
      final Uint8List bytes = _photoshop(version, merged: false, grayscale: true, width: 2, layers: [layer]);
      expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
      expect(decodePortable(bytes).bytes, [0, 0, 0, 0, 72, 72, 72, 175]);
    });

    test('${version.name} applies isolated group opacity once, in stacking order', () {
      final Uint8List bytes = _photoshop(
        version,
        merged: false,
        layers: [
          _pixel(rgb: (0, 0, 255)),
          _folder(3),
          _pixel(rgb: (0, 255, 0)),
          _pixel(),
          _folder(1, opacity: 128),
        ],
      );
      expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
      expect(decodePortable(bytes).bytes, [128, 0, 127, 255]);
    });

    test('${version.name} clips layers to their base, including a hidden one', () {
      for (final (bool hidden, List<int> expected) in [
        (false, [0, 0, 255, 255, 0, 255, 0, 255]),
        (true, [0, 0, 255, 255, 0, 0, 255, 255]),
      ]) {
        final Uint8List bytes = _photoshop(
          version,
          merged: false,
          width: 2,
          layers: [
            _pixel(width: 2, rgb: (0, 0, 255)),
            _pixel(x: 1, flags: hidden ? 2 : 0),
            _pixel(width: 2, rgb: (0, 255, 0), clipping: 1),
          ],
        );
        expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
        expect(decodePortable(bytes).bytes, expected);
      }
    });

    test('${version.name} fades a pass-through group over its backdrop', () {
      final Uint8List bytes = _photoshop(
        version,
        merged: false,
        layers: [
          _pixel(rgb: (0, 0, 255)),
          _folder(3),
          _pixel(),
          _folder(1, opacity: 51, passThrough: true),
        ],
      );
      expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
      expect(decodePortable(bytes).bytes, [51, 0, 204, 255]);
    });

    test('${version.name} ignores an empty layer unless its pixels are missing', () {
      Uint8List encode(List<PsdTaggedBlock> blocks) => _photoshop(
        version,
        merged: false,
        layers: [
          _pixel(),
          _pixel(width: 0, blocks: blocks),
        ],
      );
      expect(inspectSource(encode(const [])), {SourceFeature.photoshopLayers});
      expect(decodePortable(encode(const [])).bytes, [255, 0, 0, 255]);
      final Uint8List text = encode([PsdTaggedBlock(key: 'TySh', data: Uint8List(4))]);
      expect(inspectSource(text), contains(SourceFeature.missingComposite));
    });

    test('${version.name} casts a hard shadow away from its light', () {
      final Uint8List bytes = _photoshop(
        version,
        merged: false,
        width: 3,
        layers: [_pixel(effect: .dropShadow, size: 0, distance: 1)],
      );
      expect(inspectSource(bytes), {SourceFeature.photoshopLayers});
      final Uint8List output = decodePortable(bytes).bytes;
      expect(output.sublist(0, 4), [255, 0, 0, 255]);
      // The default opacity of the effect applies to the white shadow.
      expect(output.sublist(4, 7), [255, 255, 255]);
      expect(output.sublist(8), [0, 0, 0, 0]);
    });

    test('${version.name} requires a genuine composite for unsupported visible layers', () {
      for (final PsdLayer layer in [
        _pixel(effect: .patternOverlay),
        _pixel(effect: .stroke, overprint: true),
        _pixel(effect: .dropShadow, distance: 9000),
        _pixel(clipping: 1),
        _pixel(flags: 2),
        _pixel(width: 0),
        _folder(1),
        _folder(3),
      ]) {
        final Uint8List bytes = _photoshop(version, merged: false, layers: [layer]);
        expect(inspectSource(bytes), contains(SourceFeature.missingComposite));
        expect(() => decodePortable(bytes), throwsFormatException);
        final Uint8List merged = _photoshop(version, merged: true, layers: [layer]);
        expect(inspectSource(merged), {SourceFeature.photoshop});
        expect(decodePortable(merged).bytes, [255, 255, 255, 255]);
      }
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

  test('stacks beyond the memory or time budget are refused before decoding', () {
    final PsdLayer wide = _pixel(width: 4000, height: 3000);
    PsdDocument stack(List<PsdLayer> layers) => PsdDocument(
      version: .psd,
      width: 4000,
      height: 3000,
      channels: 3,
      depth: 8,
      colorMode: .rgb,
      layers: layers,
      mergedImage: const [],
    );
    expect(photoshopLayers(stack(List.filled(8, wide))), isNotNull);
    expect(photoshopLayers(stack(List.filled(9, wide))), isNull);
    expect(photoshopLayers(stack([_pixel(width: 4000, height: 3000, effect: .dropShadow, size: 5)])), isNotNull);
    expect(photoshopLayers(stack([_pixel(width: 4000, height: 3000, effect: .dropShadow, size: 250)])), isNull);
  });
}
