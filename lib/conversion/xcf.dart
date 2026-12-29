/// Builds tiled scenes from XCF drawables.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:compose/compose.dart';
import 'package:compose/gimp.dart';
import 'package:xcfkit/xcfkit.dart';

/// Builds a scene without reading pixels or following links.
///
/// XCF stores the top layer first. Groups, masks and their offsets stay in
/// document space. Unsupported operations reject the stack before painting.
/// Samples are interpreted as sRGB or linear sRGB, without ICC conversion.
Composition? xcfLayers(XcfDocument document, {required double maxWork}) {
  // XcfKit reports corrected property lengths as compatibility warnings.
  // Rendering only uses validated properties and the pixels inside the file.
  if (document.floatingSelection != null) {
    return null;
  }
  try {
    final Composition scene = Composition(_layers(document, document.layerTree));
    if (scene.layers.isEmpty || scene.estimateWork(width: document.width, height: document.height) > maxWork) {
      return null;
    }
    return scene;
  } on XcfUnsupportedException {
    return null;
  }
}

/// Resolves GIMP AUTO properties, including signed snapshots.
int _property(XcfLayer layer, int key, int fallback) {
  final int raw = layer.properties.property(key)?.integer ?? 0;
  return raw == 0 ? fallback : raw.toSigned(32).abs();
}

/// Resolves the blend and composite spaces independently.
LayerBlending? _blending(XcfLayer layer, GimpBlendMode operation) {
  final bool legacy = operation.isLegacy;
  final bool normal = operation.mode == .normal;
  final int composite = _property(layer, XcfPropertyId.compositeMode, normal ? 1 : 2);
  if (composite != 1 && composite != 2) {
    throw const XcfUnsupportedException('Unsupported composite extent');
  }
  bool linear(int space) => switch (space) {
    1 => true,
    2 || 4 => false,
    _ => throw const XcfUnsupportedException('Unsupported colour space'),
  };
  final bool perceptual = operation.usesPerceptualBlend;
  // Convert renders sRGB samples. The editor supplies its own Lab conversion.
  final bool lch = operation == .lchColor;
  final bool blend =
      lch || (!normal && linear(_property(layer, XcfPropertyId.blendSpace, legacy || perceptual ? 2 : 1)));
  final bool accumulate = linear(_property(layer, XcfPropertyId.compositeSpace, legacy ? 2 : 1));
  if (normal && !accumulate && composite == 1) {
    return null;
  }
  return LayerBlending(
    function: lch ? ExtendedBlend.lchColorLinearSrgb.apply : operation.formula?.apply,
    linearBlend: blend,
    linearComposite: accumulate,
    clipToBackdrop: composite == 2,
    legacyAlpha: legacy && !normal,
    transfer: .srgbToe,
  );
}

/// Preserves group boundaries while skipping hidden subtrees.
Iterable<ComposeLayer> _layers(XcfDocument document, List<XcfLayerNode> nodes) sync* {
  for (final XcfLayerNode node in nodes.reversed) {
    final XcfLayer layer = node.layer;
    if (!layer.visible || layer.opacity == 0) {
      continue;
    }
    final GimpBlendMode? operation = GimpBlendMode.fromId(layer.mode);
    if (operation == null ||
        layer.showMask ||
        layer.effects.isNotEmpty ||
        !(layer.opacity >= 0 && layer.opacity <= 1)) {
      throw const XcfUnsupportedException('Unsupported XCF layer');
    }
    TilePainter? mask;
    if (layer.mask case final XcfChannel channel when layer.applyMask) {
      if (channel.effects.isNotEmpty || channel.raster.width != layer.width || channel.raster.height != layer.height) {
        throw const XcfUnsupportedException('Unsupported mask');
      }
      mask = _paint(document, layer, channel.raster, mask: true);
    }
    if (layer.isGroup) {
      final bool pass = operation == .passThrough;
      yield ComposeLayer.group(
        children: _layers(document, node.children),
        mode: operation.mode,
        mask: mask,
        opacity: layer.opacity,
        passThrough: pass,
        blending: pass ? null : _blending(layer, operation),
      );
    } else {
      final XcfRaster? raster = layer.raster;
      if (raster == null || operation == .passThrough || layer.width != raster.width || layer.height != raster.height) {
        throw const XcfUnsupportedException('Missing raster');
      }
      yield ComposeLayer(
        bounds: _bounds(layer),
        paint: _paint(document, layer, raster, mask: false),
        mode: operation.mode,
        mask: mask,
        opacity: layer.opacity,
        blending: _blending(layer, operation),
      );
    }
  }
}

/// XCF stores masks in the same local coordinates as their layer.
ComposeRegion _bounds(XcfLayer layer) =>
    ComposeRegion(left: layer.x, top: layer.y, width: layer.width, height: layer.height);

/// Reads only the intersecting part of the drawable, retaining floating samples.
TilePainter _paint(XcfDocument document, XcfLayer layer, XcfRaster raster, {required bool mask}) {
  final ComposeRegion bounds = _bounds(layer);
  final int stride = document.precision.bytesPerComponent;
  final int channels = mask ? 1 : layer.type.components;
  if (raster.bytesPerPixel != channels * stride) {
    throw const XcfUnsupportedException('Invalid raster layout');
  }
  final Uint8List? palette = !mask && layer.type.colorMode == .indexed ? document.palette : null;
  return (tile, output) {
    final int left = math.max(tile.left, bounds.left);
    final int top = math.max(tile.top, bounds.top);
    final int width = math.min(tile.left + tile.width, bounds.left + bounds.width) - left;
    final int height = math.min(tile.top + tile.height, bounds.top + bounds.height) - top;
    if (width <= 0 || height <= 0) {
      return;
    }
    final ByteData bytes = ByteData.sublistView(
      raster.readRegion(x: left - bounds.left, y: top - bounds.top, width: width, height: height),
    );
    double sample(int index) {
      final double value = XcfPixels.readSample(bytes, index * stride, document.precision);
      return value.isFinite ? value : 0;
    }

    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final int index = (y * width + x) * channels;
        final int target = (y + top - tile.top) * tile.width + x + left - tile.left;
        if (mask) {
          output[target] = sample(index).clamp(0, 1);
          continue;
        }
        final double alpha = layer.type.hasAlpha ? sample(index + channels - 1).clamp(0, 1) : 1;
        final int entry = palette == null ? 0 : bytes.getUint8(index) * 3;
        if (palette != null && entry + 2 >= palette.length) {
          throw const XcfFormatException('Missing palette colour');
        }
        for (int c = 0; c < 3; c++) {
          final double value = palette == null
              ? sample(index + (layer.type.colorMode == .rgb ? c : 0))
              : palette[entry + c] / 255;
          output[target * 4 + c] = alpha * (document.precision.isLinear ? TransferCurve.srgb.encode(value, c) : value);
        }
        output[target * 4 + 3] = alpha;
      }
    }
  };
}
