import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:focale_compress/data/image_codec.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_tools/files.dart';
import 'package:focale_tools/labels.dart';
import 'package:forui/forui.dart';

/// Shows the actual encoded bytes, clipped to one side of a movable divider.
class Comparison extends StatefulWidget {
  /// Only the selected file is loaded for display.
  final SourceFile source;

  /// Null while a newer encoding is in flight.
  final Result? result;

  /// Creates a synchronized before/after comparison.
  const Comparison({super.key, required this.source, required this.result});

  @override
  State<Comparison> createState() => _ComparisonState();
}

/// Holds the position and magnification across quality adjustments.
class _ComparisonState extends State<Comparison> {
  /// Never render an unvalidated or oversized input.
  Future<Uint8List>? _before;

  /// Pair of display-ready files. Only AVIF requires a separate display copy.
  Future<(Uint8List, Uint8List)>? _pair;

  /// Preserve the last successful comparison while the next is prepared.
  Result? _shown;

  /// Portion of the viewport occupied by the original.
  double _split = .5;

  /// Scale relative to the fitted picture, with a matching pan offset.
  double _zoom = 1;
  Offset _offset = Offset.zero;

  /// Scale captured at the beginning of a pinch.
  double _initial = 1;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(Comparison oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  /// A new source gets a new keyed widget, while revised results reuse the source.
  void _update() {
    final Result? result = widget.result;
    if (result == null || identical(_shown?.output.bytes, result.output.bytes)) return;
    _shown = result;
    final Future<Uint8List> before = _before ??=
        (result.original ? Future.value(result.output.bytes) : widget.source.read()).then(previewBytes);
    _pair = (before, result.original ? before : previewBytes(result.output.bytes)).wait.catchError((Object error) {
      // A settings change may have interrupted a shared codec worker.
      if (mounted && identical(_before, before)) _before = null;
      throw error;
    });
  }

  /// Constrains the pan so the image never leaves the viewport.
  void _move(Size bounds, Size fitted, double zoom, Offset delta) {
    setState(() {
      _zoom = zoom.clamp(1, 128);
      final double dx = math.max(0, (fitted.width * _zoom - bounds.width) / 2);
      final double dy = math.max(0, (fitted.height * _zoom - bounds.height) / 2);
      _offset = Offset((_offset.dx + delta.dx).clamp(-dx, dx), (_offset.dy + delta.dy).clamp(-dy, dy));
    });
  }

  /// Accessible to drag, keyboard and screen-reader users.
  void _slide(double value) => setState(() => _split = value.clamp(0, 1));

  @override
  Widget build(BuildContext context) {
    final Result? shown = _shown;
    if (shown == null) return const Center(child: FCircularProgress());
    return FutureBuilder<(Uint8List, Uint8List)>(
      future: _pair,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text(t.images.noPreview));
        if (!snapshot.hasData) return const Center(child: FCircularProgress());
        final (Uint8List before, Uint8List after) = snapshot.requireData;
        return LayoutBuilder(
          builder: (context, bounds) {
            final Candidate output = shown.output;
            final Size size = Size(bounds.maxWidth, math.max(1, bounds.maxHeight - 52));
            final double fit = math.min(1, math.min(size.width / output.width, size.height / output.height));
            final Size fitted = Size(output.width * fit, output.height * fit);
            final double actual = 1 / fit;
            final FThemeData theme = context.theme;
            Widget picture(Uint8List bytes) => Transform.translate(
              offset: _offset,
              child: Center(
                child: Transform.scale(
                  scale: _zoom,
                  child: Image.memory(
                    bytes,
                    width: fitted.width,
                    height: fitted.height,
                    fit: .fill,
                    gaplessPlayback: true,
                    filterQuality: _zoom * fit >= 1 ? FilterQuality.none : FilterQuality.medium,
                    errorBuilder: (context, error, stack) => Center(child: Text(t.images.noPreview)),
                  ),
                ),
              ),
            );
            void zoom(double value) => _move(size, fitted, value, Offset.zero);
            return Column(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Stack(
                      fit: .expand,
                      children: [
                        GestureDetector(
                          behavior: .opaque,
                          onDoubleTap: () => zoom(_zoom == 1 ? math.max(2, actual) : 1),
                          onScaleStart: (_) => _initial = _zoom,
                          onScaleUpdate: (event) => _move(size, fitted, _initial * event.scale, event.focalPointDelta),
                          child: CustomPaint(
                            painter: const _Checkerboard(),
                            child: Stack(
                              fit: .expand,
                              children: [
                                ClipRect(clipper: _Side(_split, true), child: picture(before)),
                                ClipRect(clipper: _Side(_split, false), child: picture(after)),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 10,
                          right: 10,
                          child: IgnorePointer(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Align(alignment: .centerLeft, child: _Tag(t.compress.original)),
                                ),
                                const SizedBox(width: 16),
                                Flexible(
                                  child: Align(alignment: .centerRight, child: _Tag(t.compress.result)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: (_split * size.width - 22).clamp(0, math.max(0, size.width - 44)),
                          child: Semantics(
                            label: t.compress.compare,
                            enabled: true,
                            increasedValue: '${((_split + .05).clamp(0, 1) * 100).round()} %',
                            decreasedValue: '${((_split - .05).clamp(0, 1) * 100).round()} %',
                            value: '${(_split * 100).round()} %',
                            onIncrease: () => _slide(_split + .05),
                            onDecrease: () => _slide(_split - .05),
                            child: CallbackShortcuts(
                              bindings: {
                                const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _slide(_split - .05),
                                const SingleActivator(LogicalKeyboardKey.arrowRight): () => _slide(_split + .05),
                              },
                              child: Focus(
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.resizeColumn,
                                  child: GestureDetector(
                                    behavior: .opaque,
                                    onHorizontalDragUpdate: (event) => _slide(_split + event.delta.dx / size.width),
                                    child: SizedBox(
                                      width: 44,
                                      child: Stack(
                                        alignment: .center,
                                        children: [
                                          Transform.translate(
                                            offset: Offset(
                                              _split * size.width -
                                                  (_split * size.width - 22).clamp(0, math.max(0, size.width - 44)) -
                                                  22,
                                              0,
                                            ),
                                            child: Container(width: 2, color: const Color(0xfffafafa)),
                                          ),
                                          DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: theme.colors.primary,
                                              shape: .circle,
                                              boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 6)],
                                            ),
                                            child: Padding(
                                              padding: const .all(7),
                                              child: Icon(
                                                FLucideIcons.chevronsLeftRight,
                                                size: 18,
                                                color: theme.colors.primaryForeground,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.result == null || snapshot.connectionState != ConnectionState.done)
                          const Center(child: FCircularProgress()),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  height: 52,
                  child: Row(
                    mainAxisAlignment: .center,
                    children: [
                      FButton.icon(
                        semanticsLabel: '−',
                        variant: .ghost,
                        onPress: _zoom > 1 ? () => zoom(_zoom / 1.6) : null,
                        child: const Icon(FLucideIcons.minus),
                      ),
                      SizedBox(width: 65, child: Text('${(fit * _zoom * 100).round()} %', textAlign: .center)),
                      FButton.icon(
                        semanticsLabel: '+',
                        variant: .ghost,
                        onPress: _zoom < 128 ? () => zoom(_zoom * 1.6) : null,
                        child: const Icon(FLucideIcons.plus),
                      ),
                      FButton.icon(
                        semanticsLabel: _zoom == 1 ? '100 %' : t.compress.fit,
                        variant: .ghost,
                        onPress: () => zoom(_zoom == 1 ? actual : 1),
                        child: Icon(_zoom == 1 ? FLucideIcons.scan : FLucideIcons.minimize),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// One side of the dividing line in viewport coordinates.
class _Side extends CustomClipper<Rect> {
  final double fraction;
  final bool left;
  const _Side(this.fraction, this.left);
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(left ? 0 : size.width * fraction, 0, left ? size.width * fraction : size.width, size.height);
  @override
  bool shouldReclip(_Side oldClipper) => fraction != oldClipper.fraction || left != oldClipper.left;
}

/// Compact captions stay legible on both light and dark photos.
class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: const Color(0xdc101622), borderRadius: BorderRadius.circular(6)),
    child: Padding(
      padding: const .symmetric(horizontal: 9, vertical: 5),
      child: Text(text, style: context.theme.typography.body.xs, maxLines: 1, overflow: .ellipsis),
    ),
  );
}

/// Indicates transparent pixels without baking a matte into either preview.
class _Checkerboard extends CustomPainter {
  const _Checkerboard();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xff1a2332));
    final Paint paint = Paint()..color = const Color(0xff222e41);
    for (double y = 0; y < size.height; y += 12) {
      for (double x = y % 24; x < size.width; x += 24) {
        canvas.drawRect(Rect.fromLTWH(x, y, 12, 12), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard oldDelegate) => false;
}
