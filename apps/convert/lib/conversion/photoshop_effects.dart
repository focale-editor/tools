part of 'photoshop.dart';

/// Painting order of the supported effects, below and then above the fill.
const List<PsdLayerEffectType> _paintOrder = [
  .dropShadow,
  .outerGlow,
  .patternOverlay,
  .gradientOverlay,
  .colorOverlay,
  .satin,
  .innerGlow,
  .innerShadow,
  .bevelEmboss,
  .stroke,
];

/// Reads every enabled effect or refuses the whole stack.
///
/// [light] is the document-wide direction shared by linked shadows.
List<ComposeEffect> _effects(PsdLayer layer, double light, _Stack stack) {
  final PsdLayerEffects? style = layer.effects;
  if (style == null) {
    if (layer.additionalInfo.any((block) => const {'lfx2', 'lmfx', 'lrFX'}.contains(block.key))) {
      throw const _UnsupportedStack();
    }
    return const [];
  }
  if (!style.enabled) {
    return const [];
  }
  if (style.view.effects.any((effect) => effect.kind == .unknown && effect.enabled != false)) {
    throw const _UnsupportedStack();
  }
  final Map<PsdLayerEffectType, ComposeEffect> result = {};
  for (final PsdLayerEffect effect in style.effects) {
    // Recent versions keep the settings of unused effects as not present.
    if (!effect.enabled || effect.descriptor.booleanValue('present') == false) {
      continue;
    }
    if (result.containsKey(effect.type)) {
      throw const _UnsupportedStack();
    }
    result[effect.type] = _effect(effect, light, layer, stack);
  }
  return [for (final PsdLayerEffectType type in _paintOrder) ?result[type]];
}

/// Converts one effect, rejecting settings that Compose would ignore.
ComposeEffect _effect(PsdLayerEffect effect, double light, PsdLayer layer, _Stack stack) {
  final PsDescriptor descriptor = effect.descriptor;

  /// Reads a percentage as a ratio.
  double ratio(double? value) => (value ?? 0) / 100;

  /// Reads a flag, rejecting values of another type.
  bool flag(String key, {required bool fallback}) =>
      descriptor.value(key) == null ? fallback : descriptor.booleanValue(key) ?? (throw const _UnsupportedStack());

  final PsdEffectColor? source = effect.color;
  final ComposeMode? mode = PhotoshopBlendModes.fromLayerEffect(effect.blendMode);
  if (mode == null) {
    throw const _UnsupportedStack();
  }
  ComposeRgb solid() => _rgb(source ?? (throw const _UnsupportedStack()));
  final double opacity = ratio(effect.opacity);
  final double size = effect.size ?? 0;
  final double angle = effect.useGlobalAngle ? light : effect.angle ?? 120;
  try {
    switch (effect.type) {
      case .dropShadow || .innerShadow:
        final bool inner = effect.type == .innerShadow;
        final bool knockout = flag('layerConceals', fallback: true);
        if (inner && !knockout) {
          throw const _UnsupportedStack();
        }
        return ComposeShadow(
          color: solid(),
          opacity: opacity,
          mode: mode,
          size: size,
          spread: ratio(effect.spread),
          angle: angle,
          distance: effect.distance ?? 0,
          noise: ratio(effect.noise),
          inner: inner,
          knockout: knockout,
          contour: _contour(descriptor, 'TrnS'),
        );
      case .outerGlow || .innerGlow:
        // The default range leaves the falloff unchanged.
        if ((descriptor.scalarValue('Inpr') ?? 50) != 50) {
          throw const _UnsupportedStack();
        }
        final RampSampler? ramp = descriptor.value('Grad') == null ? null : _ramp(effect);
        return ComposeGlow(
          color: ramp == null ? solid() : (1, 1, 1),
          ramp: ramp,
          contour: _contour(descriptor, 'TrnS'),
          jitter: ratio(descriptor.scalarValue('ShdN')),
          opacity: opacity,
          mode: mode,
          size: size,
          spread: ratio(effect.spread),
          noise: ratio(effect.noise),
          inner: effect.type == .innerGlow,
          fromCentre: descriptor.enumerationIdentifier('glwS') == 'SrcC',
          precise: descriptor.enumerationIdentifier('GlwT') == 'PrBL',
        );
      case .satin:
        return ComposeSatin(
          color: solid(),
          size: size,
          angle: angle,
          distance: effect.distance ?? 0,
          opacity: opacity,
          mode: mode,
          invert: flag('Invr', fallback: false),
          contour: _contour(descriptor, 'MpgS') ?? ContourCurve.linear.evaluate,
        );
      case .gradientOverlay || .patternOverlay:
        return ComposeOverlay(fill: _paintEffect(effect, layer, stack), opacity: opacity, mode: mode);
      case .bevelEmboss:
        return _bevel(effect, layer, stack, angle);
      case .colorOverlay:
        return ComposeOverlay(fill: ComposeSolid(solid()), opacity: opacity, mode: mode);
      case .stroke:
        final String? paint = descriptor.enumerationIdentifier('PntT');
        if (flag('overprint', fallback: false)) {
          throw const _UnsupportedStack();
        }
        final (double outside, double inside) = switch (effect.strokePosition) {
          .outside => (size, 0.0),
          .inside => (0.0, size),
          .center => (size / 2, size / 2),
          null => throw const _UnsupportedStack(),
        };
        final ComposeFill fill = switch (paint) {
          'SClr' || null => ComposeSolid(solid()),
          'GrFl' || 'Ptrn' => _paintEffect(effect, layer, stack),
          _ => throw const _UnsupportedStack(),
        };
        return ComposeStroke(fill: fill, inside: inside, outside: outside, opacity: opacity, mode: mode);
      default:
        throw const _UnsupportedStack();
    }
  } on RangeError {
    // Compose bounds the neighbourhood of every effect.
    throw const _UnsupportedStack();
  }
}

/// Normalizes a saved RGB colour once per effect.
ComposeRgb _rgb(PsdEffectColor color) => (color.red / 255, color.green / 255, color.blue / 255);

/// Preserves corners when mapping Photoshop's 8-bit effect response.
double Function(double)? _contour(PsDescriptor descriptor, String key) {
  if (descriptor.value(key) == null) {
    return null;
  }
  final PsDescriptor object = descriptor.value(key)?.asObject() ?? (throw const _UnsupportedStack());
  final List<PsContourPoint> points = PsContour.fromDescriptor(object).points;
  if (points.length < 2 || points.length > ContourCurve.maximumPointCount) {
    throw const _UnsupportedStack();
  }
  final ContourCurve curve = ContourCurve([
    for (final PsContourPoint point in points)
      ContourPoint(
        (point.horizontal?.value ?? (throw const _UnsupportedStack())) / 255,
        (point.vertical?.value ?? (throw const _UnsupportedStack())) / 255,
        corner: point.continuous == false,
      ),
  ]);
  return curve.evaluate;
}

/// Samples a single stop channel, allowing separate colour and opacity midpoints.
typedef _Stop = ({int at, int midpoint, double value});

/// Interpolates adjacent stops with the midpoint placed at half strength.
double _sample(List<_Stop> stops, double position) {
  if (stops.isEmpty) {
    return 1;
  }
  int lo = 0;
  int hi = stops.length;
  while (lo < hi) {
    final int mid = (lo + hi) ~/ 2;
    if (stops[mid].at <= position) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo == 0) {
    return stops.first.value;
  }
  if (lo == stops.length) {
    return stops.last.value;
  }
  final _Stop a = stops[lo - 1];
  final _Stop b = stops[lo];
  final double t = (position - a.at) / (b.at - a.at);
  final double m = a.midpoint / 100;
  final double ratio = t < m ? t / (2 * m) : 1 - (1 - t) / (2 * (1 - m));
  return a.value + (b.value - a.value) * ratio;
}

/// Builds a ramp for gradient fills, strokes and glows.
RampSampler _ramp(PsdLayerEffect effect) {
  final PsdEffectGradient gradient = effect.gradient ?? (throw const _UnsupportedStack());
  if (gradient.colors.isEmpty ||
      gradient.colors.length != effect.view.gradient?.colorStops.length ||
      gradient.colors.length > 4096 ||
      gradient.opacities.length > 4096) {
    throw const _UnsupportedStack();
  }
  List<_Stop> component(int Function(PsdEffectColor color) read) => [
    for (final PsdGradientColorStop stop in gradient.colors)
      (at: stop.location, midpoint: stop.midpoint, value: read(stop.color) / 255),
  ];
  final List<List<_Stop>> channels = [
    component((c) => c.red),
    component((c) => c.green),
    component((c) => c.blue),
    [
      for (final PsdGradientOpacityStop stop in gradient.opacities)
        (at: stop.location, midpoint: stop.midpoint, value: stop.opacity / 100),
    ],
  ];
  for (final List<_Stop> stops in channels) {
    int last = 0;
    for (final _Stop stop in stops) {
      if (stop.at < last ||
          stop.at > 4096 ||
          stop.midpoint < 0 ||
          stop.midpoint > 100 ||
          !(stop.value >= 0 && stop.value <= 1)) {
        throw const _UnsupportedStack();
      }
      last = stop.at;
    }
  }
  final bool reverse = effect.view.reversed ?? false;
  return (position, samples) {
    final double location = (reverse ? 1 - position : position) * 4096;
    for (int c = 0; c < 4; c++) {
      samples[c] = _sample(channels[c], location);
    }
  };
}

/// Resolves a generated layer independently of any old preview channels.
ComposeFill _fill(PsdDescriptorAdjustment adjustment, PsdLayer layer, _Stack stack) {
  if (adjustment.fill case PsdSolidColorFill(:final color)) {
    if (color == null) {
      throw const _UnsupportedStack();
    }
    return ComposeSolid(_rgb(PsdEffectColor.fromColor(color) ?? (throw const _UnsupportedStack())));
  }
  final PsdLayerEffect effect = PsdLayerEffect(
    type: adjustment.type == .gradientFill ? .gradientOverlay : .patternOverlay,
    descriptor: adjustment.descriptor,
  );
  return _paintEffect(effect, layer, stack);
}

/// Anchors gradient geometry to the layer or document, as requested.
ComposeFill _paintEffect(PsdLayerEffect effect, PsdLayer layer, _Stack stack) {
  final PsDescriptor d = effect.descriptor;
  final double scale = (d.scalarValue('Scl ') ?? 100) / 100;
  final double angle = (effect.angle ?? 0) * math.pi / 180;
  if (!(scale > 0 && scale.isFinite) || !angle.isFinite) {
    throw const _UnsupportedStack();
  }
  if (effect.pattern case final PsdEffectPattern reference when effect.type != .gradientOverlay) {
    final PsPatternImage tile = stack.tiles.putIfAbsent(reference.id, () {
      final PsPattern source = stack.patterns[reference.id] ?? (throw const _UnsupportedStack());
      final int pixels = source.width * source.height;
      if (!source.canRenderRgba8 || pixels <= 0 || pixels > stack.maxBytes ~/ 4) {
        throw const _UnsupportedStack();
      }
      stack._bytes += pixels * 4;
      if (stack._bytes > stack.maxBytes) {
        throw const _UnsupportedStack();
      }
      return source.renderRgba8(maxPixelCount: stack.maxBytes ~/ 4);
    });
    final PsPoint? phase = effect.view.phase;
    final bool linked = effect.view.aligned ?? effect.view.linked ?? true;
    final double x = (phase?.horizontal?.value ?? 0) + (linked ? layer.rectangle.left : 0);
    final double y = (phase?.vertical?.value ?? 0) + (linked ? layer.rectangle.top : 0);
    final double a = math.cos(angle) / scale;
    final double b = math.sin(angle) / scale;
    return ComposePattern(
      rgba: tile.rgba,
      width: tile.width,
      height: tile.height,
      inverse: InverseTransform(a: a, b: b, c: -b, d: a, tx: -a * x + b * y, ty: -b * x - a * y),
    );
  }
  if (effect.type == .bevelEmboss || effect.type == .patternOverlay) {
    throw const _UnsupportedStack();
  }
  final GradientField field = switch (effect.gradientStyle) {
    .linear => .linear,
    .reflected => .reflected,
    .radial => .radial,
    .angle => .angled,
    .diamond => .diamond,
    null => throw const _UnsupportedStack(),
  };
  final bool aligned = (effect.view.aligned ?? true) && layer.rectangle.width > 0 && layer.rectangle.height > 0;
  final PsdRectangle box = layer.rectangle;
  final int w = aligned ? box.width : stack.document.width;
  final int h = aligned ? box.height : stack.document.height;
  if (w <= 0 || h <= 0) {
    throw const _UnsupportedStack();
  }
  final PsPoint? offset = effect.view.offset;
  final double x = (aligned ? box.left : 0) + w * (.5 + (offset?.horizontal?.value ?? 0) / 100);
  final double y = (aligned ? box.top : 0) + h * (.5 + (offset?.vertical?.value ?? 0) / 100);
  final double length = math.min(w / math.cos(angle).abs(), h / math.sin(angle).abs()) * scale / 2;
  final double dx = length * math.cos(angle);
  final double dy = -length * math.sin(angle);
  return ComposeGradient(
    start: field == .linear ? (x - dx, y - dy) : (x, y),
    end: (x + dx, y + dy),
    field: field,
    sample: _ramp(effect),
    dither: effect.view.dithered ?? false,
  );
}

/// Reads independent highlight and shadow settings for a bevel.
ComposeBevel _bevel(PsdLayerEffect effect, PsdLayer layer, _Stack stack, double angle) {
  final PsDescriptor d = effect.descriptor;
  ComposeRgb color(PsColor? input, ComposeRgb fallback) =>
      input == null ? fallback : _rgb(PsdEffectColor.fromColor(input) ?? (throw const _UnsupportedStack()));
  final ReliefArea area = switch (d.enumerationIdentifier('bvlS')) {
    'OtrB' => .outside,
    'InrB' || null || 'PlEb' => .inside,
    'Embs' => .both,
    'strokeEmboss' => .stroke,
    _ => throw const _UnsupportedStack(),
  };
  final double softness = switch (d.enumerationIdentifier('bvlT')) {
    'PrBL' => .12,
    'Slmt' => .25,
    'SfBL' || null => .5,
    _ => throw const _UnsupportedStack(),
  };
  final PsdLayerEffect? stroke = area == .stroke
      ? layer.effects?.effects.where((item) => item.enabled && item.type == .stroke).firstOrNull
      : null;
  final double width = stroke?.size ?? 0;
  final double altitude = switch (stack.document.decodedImageResource(PsdImageResourceIds.globalAltitude)) {
    PsdIntegerImageResource(:final int value) when effect.useGlobalAngle => value.toDouble(),
    _ => d.scalarValue('Lald') ?? 30,
  };
  return ComposeBevel(
    highlight: color(effect.view.highlightColor, (1, 1, 1)),
    shadow: color(effect.view.shadowColor, (0, 0, 0)),
    mode:
        PhotoshopBlendModes.fromLayerEffect(d.enumerationIdentifier('hglM') ?? 'Scrn') ??
        (throw const _UnsupportedStack()),
    shadowMode:
        PhotoshopBlendModes.fromLayerEffect(d.enumerationIdentifier('sdwM') ?? 'Mltp') ??
        (throw const _UnsupportedStack()),
    opacity: (d.scalarValue('hglO') ?? 75) / 100,
    shadowOpacity: (d.scalarValue('sdwO') ?? 75) / 100,
    gloss: _contour(d, 'TrnS') ?? ContourCurve.linear.evaluate,
    contour: effect.view.usesShape == true ? _contour(d, 'MpgS') : null,
    size: effect.size ?? 0,
    area: area,
    angle: angle,
    altitude: altitude,
    depth: (d.scalarValue('srgR') ?? 100) / 100,
    softness: softness,
    soften: d.scalarValue('Sftn') ?? 0,
    inward: d.enumerationIdentifier('bvlD') == 'Out ',
    outside: switch (stroke?.strokePosition) {
      .outside => width,
      .center => width / 2,
      _ => 0,
    },
    inside: switch (stroke?.strokePosition) {
      .inside => width,
      .center => width / 2,
      _ => 0,
    },
    texture: effect.view.usesTexture == true ? _paintEffect(effect, layer, stack) as ComposePattern : null,
    textureDepth: (d.scalarValue('textureDepth') ?? 100) / 100,
    textureInverted: effect.view.textureInverted ?? false,
  );
}
