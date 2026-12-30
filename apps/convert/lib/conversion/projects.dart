import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:compose/compose.dart';
import 'package:focale_convert/conversion/limits.dart';
import 'package:focale_convert/conversion/portable.dart';
import 'package:imcodec/imcodec.dart' as img;

/// Native photo projects have a ZIP signature. The manifest is verified separately.
bool isProject(Uint8List bytes) => bytes.length >= 4 && ByteData.sublistView(bytes).getUint32(0) == 0x504b0304;

/// Vector projects are UTF-8 JSON. Only the worker parses the full envelope.
bool isVectorProject(Uint8List bytes) {
  int i = 0;
  while (i < bytes.length && bytes[i] <= 32) {
    i++;
  }
  return i < bytes.length && bytes[i] == 123;
}

/// A saved project is untrusted. Never read a linked file or a retained preview.
typedef _Record = Map<String, dynamic>;

/// Reads an object from a bounded UTF-8 envelope.
_Record _project(Uint8List bytes, String format) {
  checkBytes(bytes);
  if (bytes.length > 16 * 1024 * 1024) throw const FormatException('Project metadata too large');
  final Object? root = jsonDecode(utf8.decode(bytes));
  if (root is! _Record || root['format'] != format || root['version'] != 1) {
    throw const FormatException('Unsupported project version');
  }
  return root;
}

/// Refuses unsupported appearance features before rendering a partial image.
void _reject(_Record record, Set<String> fields) {
  if (fields.any((key) => record[key] != null)) throw const FormatException('Unsupported project feature');
}

/// Only finite numbers can enter geometry or generated SVG attributes.
double _number(_Record data, String field, [double fallback = 0]) {
  final Object? raw = data[field];
  if (raw == null) return fallback;
  if (raw is! num || !raw.isFinite || raw.abs() > 1e7) throw const FormatException('Invalid geometry');
  return raw.toDouble();
}

/// A self-contained, editable RGB8 project with a single lossless raster.
Uint8List encodeProject(img.Image image) {
  final Uint8List png = img.encodePng(image);
  final Uint8List manifest = utf8.encode(
    jsonEncode({
      'format': 'focale',
      'version': 1,
      'document': {
        'id': 'convert',
        'name': 'Image',
        'width': image.width,
        'height': image.height,
        'dpi': 96,
        'colorMode': 'rgb',
        'bitsPerChannel': 8,
        'colorProfile': {'kind': 'builtIn', 'id': 'srgb'},
      },
      'rootLayerId': 'root',
      'layers': [
        {
          'id': 'root',
          'name': 'Image',
          'kind': 'group',
          'childIds': ['layer'],
          'expanded': true,
        },
        {'id': 'layer', 'name': 'Image', 'kind': 'raster', 'rasterAssetId': 'image'},
      ],
    }),
  );
  final Archive archive = Archive()
    ..addFile(ArchiveFile.bytes('manifest.json', manifest))
    ..addFile(ArchiveFile.bytes('raster/image.png', png)..compression = CompressionType.none);
  return ZipEncoder().encodeBytes(archive);
}

/// Composes the supported raster tree at document resolution, ignoring preview.png.
img.Image decodeProject(Uint8List bytes) {
  checkBytes(bytes);
  final Archive archive = ZipDecoder().decodeBytes(bytes, throwOnError: true);
  if (archive.length > 4096) throw const FormatException('Too many resources');
  int remaining = maxLayerBytes;
  Uint8List read(String path, int limit) {
    final ArchiveFile? file = archive.findFile(path);
    if (file == null ||
        !file.isFile ||
        file.isSymbolicLink ||
        file.size <= 0 ||
        file.size > limit ||
        file.size > remaining) {
      throw const FormatException('Invalid project entry');
    }
    remaining -= file.size;
    final Uint8List content = file.content;
    if (content.length != file.size || getCrc32(content) != file.crc32) {
      throw const FormatException('Corrupt project entry');
    }
    return content;
  }

  final _Record root = _project(read('manifest.json', 16 * 1024 * 1024), 'focale');
  final _Record document = root['document'] as _Record;
  final int width = document['width'] as int;
  final int height = document['height'] as int;
  if (width < 1 ||
      height < 1 ||
      width > maxPixels ~/ height ||
      (document['colorMode'] ?? 'rgb') != 'rgb' ||
      (document['bitsPerChannel'] ?? 8) != 8 ||
      (document['colorProfile']?['id'] ?? 'srgb') != 'srgb') {
    throw const FormatException('Unsupported project canvas');
  }
  _reject(root, {'animation'});
  final List<_Record> layers = (root['layers'] as List).cast<_Record>();
  final Map<String, _Record> records = {for (final item in layers) item['id'] as String: item};
  if (records.length != layers.length || records.length > maxLayers) throw const FormatException('Invalid layer count');
  final Set<String> visited = {};
  img.Image asset(String folder, String id) {
    final Uint8List payload = read('$folder/${Uri.encodeComponent(id)}.png', maxInputBytes);
    final int limit = remaining ~/ 4;
    if (limit <= 0) throw const FormatException('Project too large');
    final img.Image image = img.decodePng(
      payload,
      options: img.PngDecodeOptions(maxPixels: limit < maxPixels ? limit : maxPixels),
    );
    remaining -= image.width * image.height * 4;
    return image;
  }

  ComposeLayer build(String id, int depth) {
    if (depth > maxLayerDepth || !visited.add(id)) throw const FormatException('Invalid layer tree');
    final _Record layer = records[id] ?? (throw const FormatException('Missing layer'));
    final LayerRules rules = LayerRules(visible: layer['visible'] != false, clipped: layer['clippedToBelow'] == true);
    if (!rules.visible) return ComposeLayer(paint: (_, _) {}, rules: rules);
    _reject(layer, {
      'style',
      'compositing',
      'adjustments',
      'vectorMaskId',
      'maskSettings',
      'maskTransform',
      'artboard',
      'frameGeometry',
    });
    final _Record transform = (layer['transform'] as _Record?) ?? {};
    if (_number(transform, 'rotation') != 0 ||
        _number(transform, 'shear') != 0 ||
        _number(transform, 'scaleX', 1) != 1 ||
        _number(transform, 'scaleY', 1) != 1 ||
        transform['flipX'] == true ||
        transform['flipY'] == true) {
      throw const FormatException('Unsupported raster transform');
    }
    final double x = _number(transform, 'translateX');
    final double y = _number(transform, 'translateY');
    if (x != x.round() || y != y.round()) throw const FormatException('Subpixel translation');
    final ComposeMode mode = ComposeMode.values.byName(layer['blendMode'] as String? ?? 'normal');
    final double opacity = _number(layer, 'opacity', 1);
    TilePainter? mask;
    if (layer['maskId'] case final String maskId when layer['maskEnabled'] != false) {
      final img.Image pixels = asset('masks', maskId);
      final List offset = (layer['maskOffset'] as List?) ?? [0, 0];
      if (offset.length != 2 ||
          offset.any((value) => value is! num || !value.isFinite || value.abs() > 1e7 || value != value.round())) {
        throw const FormatException('Unsupported mask offset');
      }
      final ComposeRegion bounds = ComposeRegion(
        left: x.toInt() + (offset[0] as num).toInt(),
        top: y.toInt() + (offset[1] as num).toInt(),
        width: pixels.width,
        height: pixels.height,
      );
      final Uint8List gray = Uint8List(pixels.width * pixels.height);
      final Uint8List rgba = pixels.bytes;
      for (int i = 0; i < gray.length; i++) {
        final int index = 4 * i;
        if (rgba[index + 3] != 255 || rgba[index] != rgba[index + 1] || rgba[index] != rgba[index + 2]) {
          throw const FormatException('Invalid grayscale mask');
        }
        gray[i] = rgba[index];
      }
      mask = TileSources.mask8(bounds, gray);
    }
    if (layer['kind'] == 'group') {
      if (x != 0 || y != 0) throw const FormatException('Group translation');
      final List<String> children = (layer['childIds'] as List).cast<String>();
      return ComposeLayer.group(
        children: [for (final child in children.reversed) build(child, depth + 1)],
        mode: mode,
        opacity: opacity,
        mask: mask,
        rules: rules,
        passThrough: layer['passThrough'] == true,
      );
    }
    if (layer['kind'] != 'raster') throw const FormatException('Unsupported layer');
    final img.Image pixels = asset('raster', layer['rasterAssetId'] as String);
    final ComposeRegion bounds = ComposeRegion(
      left: x.toInt(),
      top: y.toInt(),
      width: pixels.width,
      height: pixels.height,
    );
    return ComposeLayer(
      bounds: bounds,
      paint: TileSources.rgba8(bounds, pixels.bytes),
      mask: mask,
      opacity: opacity,
      mode: mode,
      rules: rules,
    );
  }

  final String id = root['rootLayerId'] as String;
  if (records[id]?['kind'] != 'group') throw const FormatException('Invalid root');
  final Composition scene = Composition([build(id, 0)]);
  if (scene.estimateWork(width: width, height: height) > maxLayerWork) throw const FormatException('Project too large');
  return img.Image.fromRgba(
    bytes: scene.rgba8(width: width, height: height, maxPixels: maxPixels),
    width: width,
    height: height,
    copy: false,
  );
}

/// Converts current vector geometry only. Retained source markup may be stale.
Uint8List projectSvg(Uint8List bytes) {
  final _Record root = _project(bytes, 'fvector');
  final _Record scene = root['scene'] as _Record;
  _reject(scene, {'animation', 'iccProfile'});
  if ((scene['colorMode'] ?? 'rgb') != 'rgb' || (scene['colorProfile'] ?? 'srgb') != 'srgb') {
    throw const FormatException('Unsupported vector colour space');
  }
  final double width = _number(scene, 'width');
  final double height = _number(scene, 'height');
  if (width <= 0 || height <= 0 || width * height > maxPixels) throw const FormatException('Invalid artwork size');
  final StringBuffer svg = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" viewBox="0 0 $width $height">',
  );
  int count = 0;
  void draw(_Record item, int depth) {
    if (depth > 32 || ++count > 100000) throw const FormatException('Too many objects');
    if (item['visible'] == false) return;
    _reject(item, {
      'source',
      'mask',
      'artboard',
      'style',
      'filters',
      'filterBounds',
      'deferredPdf',
      'mesh',
      'symbolId',
      'graphicStyleId',
      'livePaint',
      'imageTrace',
      'blend',
      'repeat',
      'geometryEffects',
      'adjustment',
      'text',
      'paintStack',
      'widthProfile',
      'brush',
      'glyphProgram',
      'softMask',
      'filterMask',
    });
    if (item['booleanComposition'] == true ||
        item['knockout'] == true ||
        item['fillOverprint'] == true ||
        item['strokeOverprint'] == true ||
        (item['blendMode'] ?? 'normal') != 'normal' ||
        (item['strokePosition'] ?? 'center') != 'center' ||
        (item['strokeDashes'] as List?)?.isNotEmpty == true) {
      throw const FormatException('Unsupported appearance');
    }
    final _Record t = (item['transform'] as _Record?) ?? {};
    if (_number(t, 'shear') != 0) throw const FormatException('Unsupported transform');
    final double ax = _number(t, 'anchorX'), ay = _number(t, 'anchorY');
    final double sx = _number(t, 'scaleX', 1) * (t['flipX'] == true ? -1 : 1),
        sy = _number(t, 'scaleY', 1) * (t['flipY'] == true ? -1 : 1);
    final double rotation = _number(t, 'rotation') * 180 / 3.141592653589793;
    final double x = _number(t, 'translateX') + ax, y = _number(t, 'translateY') + ay;
    svg.write(
      '<g opacity="${_number(item, 'opacity', 1)}" transform="translate($x $y) rotate($rotation) scale($sx $sy) translate(${-ax} ${-ay})">',
    );
    final List children = item['children'] as List;
    if (item['geometry'] != null || item['path'] != null) {
      void paint(String key) {
        final _Record ink = item[key] as _Record;
        _reject(ink, {'content', 'pattern', 'tiling', 'gradient', 'ink', 'reference'});
        final int? color = ink['color'] as int?;
        if (color == null) {
          svg.write(' $key="none"');
          return;
        }
        final String hex = (color & 0xffffff).toRadixString(16).padLeft(6, '0');
        svg.write(' $key="#$hex" $key-opacity="${((color >> 24) & 255) / 255 * _number(item, '${key}Opacity', 1)}"');
      }

      if (item['geometry'] case final _Record geometry) {
        final double w = _number(geometry, 'width'), h = _number(geometry, 'height');
        if (geometry['shapeKind'] == 'rectangle' &&
            geometry['cornerRadii'] == null &&
            _number(geometry, 'cornerRadius') == 0) {
          svg.write('<rect width="$w" height="$h"');
        } else if (geometry['shapeKind'] == 'ellipse') {
          svg.write('<ellipse cx="${w / 2}" cy="${h / 2}" rx="${w / 2}" ry="${h / 2}"');
        } else {
          throw const FormatException('Unsupported shape');
        }
      } else {
        svg.write('<path d="');
        for (final subpath in (item['path']['subpaths'] as List).cast<_Record>()) {
          if ((subpath['operation'] ?? 'union') != 'union') throw const FormatException('Boolean path');
          final List<_Record> points = (subpath['anchors'] as List).cast<_Record>();
          if (points.isEmpty) continue;
          svg.write('M${_number(points.first, 'x')} ${_number(points.first, 'y')}');
          final bool closed = subpath['closed'] == true;
          for (int i = 1; i < points.length + (closed ? 1 : 0); i++) {
            final _Record a = points[i - 1], b = points[i % points.length];
            final double bx = _number(b, 'x'), by = _number(b, 'y');
            if (a['outX'] == null && b['inX'] == null) {
              svg.write('L$bx $by');
            } else {
              svg.write(
                'C${_number(a, 'x') + _number(a, 'outX')} ${_number(a, 'y') + _number(a, 'outY')} ${bx + _number(b, 'inX')} ${by + _number(b, 'inY')} $bx $by',
              );
            }
          }
          if (closed) svg.write('Z');
        }
        svg.write('"');
      }
      paint('fill');
      paint('stroke');
      final String cap = switch (item['strokeCap']) {
        null || 'butt' => 'butt',
        'round' => 'round',
        'square' => 'square',
        _ => throw const FormatException('Unsupported cap'),
      };
      final String join = switch (item['strokeJoin']) {
        null || 'miter' => 'miter',
        'round' => 'round',
        'bevel' => 'bevel',
        _ => throw const FormatException('Unsupported join'),
      };
      svg.write(
        ' stroke-width="${_number(item, 'strokeWidth')}" stroke-linecap="$cap" stroke-linejoin="$join" stroke-miterlimit="${_number(item, 'strokeMiterLimit', 4)}" fill-rule="${item['fillRule'] == 'evenOdd' ? 'evenodd' : 'nonzero'}"/>',
      );
    }
    for (final child in children.cast<_Record>()) {
      draw(child, depth + 1);
    }
    svg.write('</g>');
  }

  for (final item in (scene['objects'] as List).cast<_Record>()) {
    draw(item, 0);
  }
  svg.write('</svg>');
  return utf8.encode(svg.toString());
}

/// Saves editable contours without embedding a bitmap or referencing an original.
Uint8List traceProject(img.Image image, int threshold) {
  final List<List<Map<String, double>>> contours = traceOutline(image, threshold).contours((x, y) => {'x': x, 'y': y});
  final Uint8List result = utf8.encode(
    jsonEncode({
      'format': 'fvector',
      'version': 1,
      'id': 'convert',
      'name': 'Image',
      'scene': {
        'width': image.width,
        'height': image.height,
        'objects': [
          {
            'id': 'outline',
            'name': 'Outline',
            'fill': {'color': 0xff000000},
            'stroke': {'color': null},
            'strokeWidth': 0,
            'opacity': 1,
            'children': [],
            'fillRule': 'evenOdd',
            'path': {
              'id': 'path',
              'name': 'Outline',
              'subpaths': [
                for (final points in contours) {'anchors': points, 'closed': true, 'fillRule': 'evenOdd'},
              ],
            },
          },
        ],
      },
    }),
  );
  if (result.length > 16 * 1024 * 1024) throw const FormatException('Too many contours');
  return result;
}
