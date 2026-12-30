/// Builds tiled scenes from decoded Photoshop layers.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:compose/compose.dart';
import 'package:compose/photoshop.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:psdkit/psdkit.dart';

part 'photoshop_adjustments.dart';
part 'photoshop_effects.dart';

/// Builds a portable fallback for an explicitly missing Photoshop composite.
///
/// Inspection and conversion use the same eligibility rules. Pixel channels
/// stay compressed until the worker actually paints an intersecting tile.
/// Reject the whole stack if a visible operation cannot be represented, or if
/// it exceeds [maxBytes] or [maxWork].
Composition? photoshopLayers(PsdDocument document, {int maxBytes = maxLayerBytes, double maxWork = maxLayerWork}) {
  if (document.depth != 8 || !const {PsdColorMode.rgb, PsdColorMode.grayscale}.contains(document.colorMode)) {
    return null;
  }
  try {
    final _Stack stack = _Stack(document, maxBytes);
    final List<ComposeLayer> layers = stack.read(0, visible: true);
    if (stack.index != -1 || !layers.any((layer) => layer.rules.visible && layer.rules.acceptsClipping)) {
      return null;
    }
    final Composition scene = Composition(layers);
    if (scene.estimateWork(width: document.width, height: document.height) > maxWork) {
      return null;
    }
    return scene;
  } on _UnsupportedStack {
    return null;
  }
}

/// Signals an unsupported visual operation without swallowing decoder errors.
final class _UnsupportedStack implements Exception {
  const _UnsupportedStack();
}

/// Reads Photoshop's bottom-to-top records backwards to inspect folders first.
final class _Stack {
  /// Owns the lazy channels for the lifetime of the worker.
  final PsdDocument document;

  /// Maximum retained sample bytes, including embedded pattern tiles.
  final int maxBytes;

  /// Pattern tiles are shared by all references to the same resource.
  final Map<String, PsPatternImage> tiles = {};

  /// Resolves pattern definitions only when an enabled effect needs one.
  late final Map<String, PsPattern> patterns = {for (final PsPattern entry in document.patterns) entry.id: entry};

  /// Next record, starting at the topmost layer.
  int index;

  /// Sample bytes needed by the layers read so far.
  int _bytes = 0;

  /// Document-wide light direction in degrees, with Photoshop's default.
  late final double _light = switch (document.decodedImageResource(PsdImageResourceIds.globalAngle)) {
    PsdIntegerImageResource(:final int value) => value.toDouble(),
    _ => 30,
  };

  /// Starts an independent scan of the layer structure.
  _Stack(this.document, this.maxBytes) : index = document.layers.length - 1;

  /// Checks the size of a plane before its first use, without decoding it.
  void _reserve(PsdRectangle rectangle, int channels) {
    _bytes += rectangle.width * rectangle.height * channels;
    if (_bytes > maxBytes) {
      throw const _UnsupportedStack();
    }
  }

  /// Restores the painting order, whose lowest layer cannot be clipped.
  static List<ComposeLayer> _ordered(List<ComposeLayer> topFirst) {
    if (topFirst.isNotEmpty && topFirst.last.rules.clipped) {
      throw const _UnsupportedStack();
    }
    return topFirst.reversed.toList();
  }

  /// Returns a bottom-to-top list terminating at this group's divider.
  List<ComposeLayer> read(int depth, {required bool visible}) {
    if (depth > maxLayerDepth) {
      throw const _UnsupportedStack();
    }
    final List<ComposeLayer> result = [];
    while (index >= 0) {
      final PsdLayer layer = document.layers[index--];
      final PsdSectionType section = layer.sectionType;
      if (section == .boundingDivider) {
        if (depth == 0) {
          throw const _UnsupportedStack();
        }
        return _ordered(result);
      }
      final bool active = visible && layer.visible && layer.opacity > 0;
      final List<ComposeLayer>? children = section == .other ? null : read(depth + 1, visible: active);
      final bool clipped = layer.clipping != 0;
      if (!active) {
        // A hidden base still hides the layers clipped to it.
        if (!clipped) {
          result.add(_hidden);
        }
        continue;
      }
      final PsdLayerBlendingOptions options = layer.blendingOptions;
      if (options.isMalformed ||
          !options.transparencyShapesLayer ||
          options.knockout != .none ||
          options.restrictedChannels.isNotEmpty ||
          layer.additionalInfo.any(
            (block) =>
                const {'vmsk', 'vsms', 'vscg', 'vstk', 'FXid', 'FEid', 'FELS', 'artb', 'artd'}.contains(block.key),
          )) {
        throw const _UnsupportedStack();
      }
      final BlendGate? gate = _gate(layer.blendingRanges);
      ComposeFill? fill;
      if (layer.additionalInfo.any((block) => psdAdjustmentKeys.contains(block.key))) {
        final PsdAdjustment? adjustment = layer.adjustment;
        if (adjustment is PsdDescriptorAdjustment && adjustment.fill != null && children == null) {
          fill = _fill(adjustment, layer, this);
        } else {
          if (adjustment == null ||
              children != null ||
              gate != null ||
              options.fillOpacity != 255 ||
              _effects(layer, _light, this).isNotEmpty) {
            throw const _UnsupportedStack();
          }
          final TilePainter? coverage = _mask(layer);
          if (coverage != null) {
            _reserve(layer.mask!.rectangle, 1);
          }
          result.add(
            ComposeLayer.adjustment(
              adjust: _adjustment(adjustment),
              mask: coverage,
              mode: PhotoshopBlendModes.fromLayerRecord(layer.blendMode) ?? (throw const _UnsupportedStack()),
              opacity: layer.opacity / 255,
              clipped: clipped,
            ),
          );
          continue;
        }
      }
      if (children == null && fill == null && (layer.rectangle.width == 0 || layer.rectangle.height == 0)) {
        // Fills, text and smart objects can lack the pixels they should show.
        if (layer.additionalInfo.any((block) => _generatedContent.contains(block.key))) {
          throw const _UnsupportedStack();
        }
        if (!clipped) {
          result.add(_hidden);
        }
        continue;
      }
      final List<ComposeEffect> effects = _effects(layer, _light, this);
      final TilePainter? mask = _mask(layer);
      if (mask != null) {
        _reserve(layer.mask!.rectangle, 1);
      }
      // Without the setting, Photoshop lets an unlinked mask cut the effects.
      final bool maskHidesEffects = mask != null && (options.layerMaskHidesEffects ?? layer.mask!.flags & 1 == 0);
      final LayerRules rules = LayerRules(clipped: clipped, groupClipped: options.blendClippedLayers);
      if (children != null) {
        final PsdTaggedBlock? folder = layer.taggedBlock('lsct') ?? layer.taggedBlock('lsdk');
        final String key = folder != null && folder.data.length >= 12
            ? String.fromCharCodes(folder.data, 8, 12)
            : layer.blendMode;
        final bool passThrough = key == 'pass';
        if (passThrough && (gate != null || effects.isNotEmpty || options.fillOpacity != 255)) {
          throw const _UnsupportedStack();
        }
        result.add(
          ComposeLayer.group(
            children: children,
            mask: mask,
            opacity: layer.opacity / 255,
            fillOpacity: options.fillOpacity / 255,
            effects: effects,
            maskHidesEffects: maskHidesEffects,
            groupInterior: options.blendInteriorEffects,
            blendGate: gate,
            passThrough: passThrough,
            mode: passThrough ? .normal : PhotoshopBlendModes.fromLayerRecord(key) ?? (throw const _UnsupportedStack()),
            rules: rules,
          ),
        );
        continue;
      }
      if (fill != null) {
        final ComposeFill paint = fill;
        result.add(
          ComposeLayer(
            bounds: ComposeRegion(width: document.width, height: document.height),
            paint: (region, output) => output.setAll(
              0,
              paint.renderFill((
                left: region.left.toDouble(),
                top: region.top.toDouble(),
                width: region.width,
                height: region.height,
              )),
            ),
            mask: mask,
            maskHidesEffects: maskHidesEffects,
            mode: PhotoshopBlendModes.fromLayerRecord(layer.blendMode) ?? (throw const _UnsupportedStack()),
            opacity: layer.opacity / 255,
            fillOpacity: options.fillOpacity / 255,
            groupInterior: options.blendInteriorEffects,
            blendGate: gate,
            effects: effects,
            rules: rules,
          ),
        );
        continue;
      }
      final ComposeRegion bounds = _bounds(layer.rectangle);
      final PsdChannel red = layer.channel(0) ?? (throw const _UnsupportedStack());
      final bool gray = document.colorMode == .grayscale;
      final PsdChannel green = gray ? red : layer.channel(1) ?? (throw const _UnsupportedStack());
      final PsdChannel blue = gray ? red : layer.channel(2) ?? (throw const _UnsupportedStack());
      final PsdChannel? alpha = layer.channel(-1);
      _reserve(layer.rectangle, (gray ? 1 : 3) + (alpha == null ? 0 : 1));
      result.add(
        ComposeLayer(
          bounds: bounds,
          paint: TileSources.planar8(
            bounds,
            red: () => red.data,
            green: () => green.data,
            blue: () => blue.data,
            alpha: alpha == null ? null : () => alpha.data,
          ),
          mode: PhotoshopBlendModes.fromLayerRecord(layer.blendMode) ?? (throw const _UnsupportedStack()),
          opacity: layer.opacity / 255,
          fillOpacity: options.fillOpacity / 255,
          effects: effects,
          mask: mask,
          maskHidesEffects: maskHidesEffects,
          groupInterior: options.blendInteriorEffects,
          blendGate: gate,
          rules: rules,
        ),
      );
    }
    if (depth != 0) {
      throw const _UnsupportedStack();
    }
    return _ordered(result);
  }
}

/// Stands for a base without pixels, so that its clipped layers disappear too.
final ComposeLayer _hidden = ComposeLayer(paint: (_, _) {}, rules: const LayerRules(visible: false));

/// Blocks whose content is generated by Photoshop rather than painted.
const Set<String> _generatedContent = {
  'SoCo', 'GdFl', 'PtFl', 'vogk', 'TySh', 'tySh', 'SoLd', 'SoLE', 'PlLd', 'plLd', //
};

/// Converts a saved channel rectangle to document coordinates.
ComposeRegion _bounds(PsdRectangle rectangle, {PsdRectangle? relativeTo}) => ComposeRegion(
  left: rectangle.left + (relativeTo?.left ?? 0),
  top: rectangle.top + (relativeTo?.top ?? 0),
  width: rectangle.width,
  height: rectangle.height,
);

/// Converts split handles for the composite and each component channel.
BlendGate? _gate(Uint8List bytes) {
  if (bytes.length % 8 != 0) {
    throw const _UnsupportedStack();
  }
  final ByteData data = ByteData.sublistView(bytes);
  bool neutral = true;
  for (int i = 0; i < bytes.length; i += 4) {
    if (data.getUint32(i) != 0x0000ffff) {
      neutral = false;
      break;
    }
  }
  if (neutral) {
    return null;
  }
  if (bytes.length > 32) {
    throw const _UnsupportedStack();
  }
  ToneRange range(int i) {
    if (bytes[i] > bytes[i + 1] || bytes[i + 1] > bytes[i + 2] || bytes[i + 2] > bytes[i + 3]) {
      throw const _UnsupportedStack();
    }
    return ToneRange(
      shadowStart: bytes[i] / 255,
      shadowEnd: bytes[i + 1] / 255,
      highlightStart: bytes[i + 2] / 255,
      highlightEnd: bytes[i + 3] / 255,
    );
  }

  TonePair pair(int i) => i >= bytes.length ? const TonePair() : TonePair(source: range(i), underlying: range(i + 4));
  return BlendGate(gray: pair(0), red: pair(8), green: pair(16), blue: pair(24));
}

/// Supports enabled, unfeathered user masks including relative positioning.
TilePainter? _mask(PsdLayer layer) {
  final PsdLayerMask? mask = layer.mask;
  final PsdChannel? channel = layer.channel(-2);
  if (layer.channel(-3) != null || mask?.realRectangle != null) {
    throw const _UnsupportedStack();
  }
  if (mask == null && channel == null) {
    return null;
  }
  if (mask == null) {
    throw const _UnsupportedStack();
  }
  if (mask.flags & 2 != 0) {
    return null;
  }
  if (channel == null || mask.flags & ~7 != 0) {
    throw const _UnsupportedStack();
  }
  if (mask.rectangle.width == 0 || mask.rectangle.height == 0) {
    // An untouched Photoshop mask can have no stored samples. Every pixel
    // then lies outside its rectangle and takes the default coverage.
    final int value = mask.flags & 4 == 0 ? mask.defaultColor : 255 - mask.defaultColor;
    return value == 255 ? null : (_, output) => output.fillRange(0, output.length, value / 255);
  }
  final ComposeRegion bounds = _bounds(mask.rectangle, relativeTo: mask.flags & 1 == 0 ? null : layer.rectangle);
  late final TilePainter read = TileSources.mask8(
    bounds,
    channel.data,
    outside: mask.defaultColor,
    inverted: mask.flags & 4 != 0,
  );
  return (region, output) => read(region, output);
}
