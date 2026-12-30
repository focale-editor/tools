import 'dart:typed_data';

import 'package:compose/compose.dart';
import 'package:focale_convert/conversion/photoshop.dart';
import 'package:focale_convert/conversion/xcf.dart';
import 'package:psdkit/psdkit.dart';
import 'package:test/test.dart';
import 'package:xcfkit/xcfkit.dart';

/// Encodes and decodes each test stack before requesting a scene.
Composition? _photoshop(List<PsdLayer> layers) {
  final PsdDocument document = PsdDocument(
    version: .psd,
    width: 4,
    height: 1,
    layers: layers,
    channels: 3,
    depth: 8,
    colorMode: .rgb,
    mergedImage: [for (int c = 0; c < 3; c++) Uint8List(4)],
  );
  return photoshopLayers(
    PsdCodec.decode(PsdCodec.encode(document), options: const PsdReadOptions(lazyPixels: true)),
    maxBytes: 1024,
    maxWork: 1e8,
  );
}

/// Opaque red pixels with one transparent neighbour.
PsdLayer _base() => PsdLayer(
  name: 'Paint',
  rectangle: const PsdRectangle.fromSize(width: 3, height: 1),
  channels: [
    for (int id = -1; id <= 2; id++) PsdChannel(id: id, data: Uint8List.fromList(List.filled(3, id <= 0 ? 255 : 0))),
  ],
);

/// Checks tile independence including a final tile shorter than the others.
Uint8List _pixels(Composition scene) {
  Uint8List render(int tileSize) => scene.rgba8(width: 4, height: 1, maxPixels: 4, tileSize: tileSize);
  final Uint8List result = render(4);
  expect(render(3), result);
  expect(render(1), result);
  return result;
}

void main() {
  test('an adjustment reads the backdrop without adding opaque pixels', () {
    final PsdLayer adjustment = PsdLayer(
      name: 'Invert',
      rectangle: const PsdRectangle.fromSize(width: 0, height: 0),
    ).withAdjustment(PsdInvertAdjustment());
    final Uint8List result = _pixels(_photoshop([_base(), adjustment])!);
    expect(result.take(4), [0, 255, 255, 255]);
    expect(result.last, 0);
    expect(_photoshop([adjustment]), isNull);
  });
  test('an empty Photoshop mask applies its outside coverage to the entire adjustment', () {
    const PsdRectangle empty = PsdRectangle.fromSize(width: 0, height: 0);
    Uint8List apply(int color, int flags) {
      final Uint8List metadata = Uint8List(20)
        ..[16] = color
        ..[17] = flags;
      final PsdLayer layer = PsdLayer(
        name: 'Invert',
        rectangle: empty,
        mask: PsdLayerMask(rectangle: empty, defaultColor: color, flags: flags, data: metadata),
        channels: [PsdChannel(id: -2, data: Uint8List(0))],
      ).withAdjustment(PsdInvertAdjustment());
      return _pixels(_photoshop([_base(), layer])!);
    }

    expect(apply(255, 0).take(4), [0, 255, 255, 255]);
    expect(apply(0, 0).take(4), [255, 0, 0, 255]);
    expect(apply(0, 4).take(4), [0, 255, 255, 255]);
  });
  test('Photoshop rounds luma, partitions posterize codes and applies exposure in linear light', () {
    final PsdLayer base = PsdLayer(
      name: 'Samples',
      rectangle: const PsdRectangle.fromSize(width: 3, height: 1),
      channels: [
        PsdChannel(id: 0, data: Uint8List.fromList([255, 63, 64])),
        PsdChannel(id: 1, data: Uint8List.fromList([0, 64, 128])),
        PsdChannel(id: 2, data: Uint8List.fromList([0, 191, 0])),
      ],
    );
    Uint8List apply(PsdAdjustment adjustment) {
      final PsdLayer layer = PsdLayer(
        name: 'Adjustment',
        rectangle: const PsdRectangle.fromSize(width: 0, height: 0),
      ).withAdjustment(adjustment);
      return _pixels(_photoshop([base, layer])!);
    }

    expect(apply(PsdSingleValueAdjustment(type: .threshold, value: 76)).take(4), [255, 255, 255, 255]);
    expect(apply(PsdSingleValueAdjustment(type: .posterize, value: 4)).sublist(4, 8), [0, 85, 170, 255]);
    expect(apply(PsdExposureAdjustment(exposure: .8, offset: -.02, gamma: 1.2)).sublist(8, 12), [90, 174, 0, 255]);
  });
  test('a solid fill needs no cached raster or backdrop', () {
    final PsdSolidColorFill green = PsdSolidColorFill.create(color: PsColor.rgb(red: 0, green: 255, blue: 0));
    final PsdLayer layer = PsdLayer(
      name: 'Fill',
      rectangle: const PsdRectangle.fromSize(width: 0, height: 0),
    ).withAdjustment(PsdDescriptorAdjustment(blockKey: 'SoCo', type: .solidColor, descriptor: green.descriptor));
    final Uint8List result = _pixels(_photoshop([layer])!);
    expect(result, [
      for (int x = 0; x < 4; x++) ...[0, 255, 0, 255],
    ]);
  });
  test('a custom gradient follows layer geometry', () {
    final PsdLayerEffect overlay = PsdLayerEffect.create(
      type: .gradientOverlay,
      angle: 0,
      gradient: const PsdEffectGradient(
        colors: [
          PsdGradientColorStop(color: PsdEffectColor.black, location: 0),
          PsdGradientColorStop(color: PsdEffectColor(alpha: 255, red: 255, green: 255, blue: 255), location: 4096),
        ],
      ),
    );
    final Uint8List result = _pixels(
      _photoshop([
        _base().withEffects(PsdLayerEffects.create(effects: [overlay])),
      ])!,
    );
    expect(result[0], lessThan(result[8]));
    expect(result[4], closeTo(128, 1));
    expect(result.last, 0);
  });
  for (final PsdLayerEffectType type in [PsdLayerEffectType.satin, PsdLayerEffectType.bevelEmboss]) {
    test('a saved ${type.name} operates on the original shape', () {
      final PsdLayerEffect effect = PsdLayerEffect.create(type: type, size: 1, distance: 1);
      final Composition scene = _photoshop([
        _base().withEffects(PsdLayerEffects.create(effects: [effect])),
      ])!;
      expect(scene.layers.single.effects, hasLength(1));
      expect(_pixels(scene).last, 0);
    });
  }
  test('an XCF mask follows its offset and the topmost layer blends last', () {
    final XcfLayer base = XcfLayer.rgba(
      name: 'Blue',
      width: 4,
      height: 1,
      pixels: [
        for (int x = 0; x < 4; x++) ...[0, 0, 255, 255],
      ],
    );
    final XcfLayer top = XcfLayer.rgba(name: 'Red', width: 2, height: 1, x: 1, pixels: [255, 0, 0, 255, 255, 0, 0, 255])
        .copyWith(
          mask: XcfChannel(
            name: 'Reveal',
            raster: XcfRaster(width: 2, height: 1, bytesPerPixel: 1, bytes: [0, 255]),
          ),
        );
    final Uint8List file = XcfCodec.encode(XcfDocument(width: 4, height: 1, layers: [top, base]));
    final XcfDocument read = XcfCodec.open(XcfMemoryInput(file));
    expect(read.layers.first.raster!.isLazy, isTrue);
    expect(xcfLayers(read, maxWork: 1), isNull);
    expect(_pixels(xcfLayers(read, maxWork: 1e6)!), [0, 0, 255, 255, 0, 0, 255, 255, 255, 0, 0, 255, 0, 0, 255, 255]);
  });
  test('XCF grain merge and linear light keep different formulas for the same family', () {
    final XcfLayer base = XcfLayer.rgba(name: 'Base', width: 1, height: 1, pixels: [96, 96, 96, 255]);
    int red(int mode) {
      final XcfLayer top = XcfLayer.rgba(name: 'Top', width: 1, height: 1, pixels: [192, 192, 192, 255]).copyWith(
        properties: [XcfProperty.integer(type: XcfPropertyId.mode, value: mode)],
      );
      final XcfDocument document = XcfDocument(width: 4, height: 1, layers: [top, base]);
      return _pixels(xcfLayers(document, maxWork: 1e6)!).first;
    }

    expect(red(47), closeTo(160.5, .5));
    expect(red(50), 225);
  });
  test('XCF LCh colour takes the lightness of the backdrop in D50 Lab', () {
    final XcfLayer base = XcfLayer.rgba(name: 'Red', width: 2, height: 1, pixels: [255, 0, 0, 255, 255, 0, 0, 255]);
    final XcfLayer top = XcfLayer.rgba(
      name: 'Grey and red',
      width: 2,
      height: 1,
      pixels: [128, 128, 128, 255, 255, 0, 0, 255],
    ).copyWith(properties: [XcfProperty.integer(type: XcfPropertyId.mode, value: 26)]);
    final XcfDocument document = XcfDocument(width: 4, height: 1, layers: [top, base]);

    // D50 relative luminance of sRGB red is 0.22248, or grey 130 in sRGB8.
    expect(_pixels(xcfLayers(document, maxWork: 1e6)!).take(8), [130, 130, 130, 255, 255, 0, 0, 255]);
  });
  test('a corrected XCF metadata length does not invalidate saved pixels', () {
    final XcfDocument document = XcfDocument(
      width: 4,
      height: 1,
      layers: [
        XcfLayer.rgba(name: 'Saved', width: 1, height: 1, pixels: [40, 80, 120, 255]),
      ],
      warnings: ['Corrected length of property 48 at 1111: 28 to 32'],
    );
    expect(_pixels(xcfLayers(document, maxWork: 1e6)!).take(4), [40, 80, 120, 255]);
  });
  test('only visible unsupported XCF layers prevent composition', () {
    final XcfLayer base = XcfLayer.rgba(name: 'Base', width: 1, height: 1, pixels: [255, 0, 0, 255]);
    XcfLayer layer(bool visible) => base.copyWith(
      properties: [
        XcfProperty.integer(type: XcfPropertyId.mode, value: 222),
        XcfProperty.integer(type: XcfPropertyId.visible, value: visible ? 1 : 0),
      ],
    );
    Composition? scene(bool visible) =>
        xcfLayers(XcfDocument(width: 4, height: 1, layers: [layer(visible), base]), maxWork: 1e6);
    expect(scene(true), isNull);
    expect(_pixels(scene(false)!).take(4), [255, 0, 0, 255]);
  });
}
