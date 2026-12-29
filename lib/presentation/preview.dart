import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/presentation/sources.dart';
import 'package:focale_booklet/shared/button_label.dart';
import 'package:forui/forui.dart';

/// Switches between the printer sheet, bound book and source selection.
class Preview extends ConsumerWidget {
  /// Open file metadata.
  final Source file;

  /// Creates the preview and navigation panel.
  const Preview({super.key, required this.file});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Plan plan = ref.watch(planProvider)!;
    final Settings settings = plan.settings;
    final FThemeData theme = context.theme;
    final int unit = plan.layout.zine ? 8 : 4;
    final int padding = (-plan.count) % unit;
    final int blanks = padding + (settings.proof ? 0 : file.pages.where((n) => n == null).length);
    final bool pages = settings.view == ViewMode.pages;
    return Padding(
      padding: const .fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: pages ? .min : .max,
        children: [
          Row(
            children: [
              Icon(file.parts.length == 1 ? FLucideIcons.fileText : FLucideIcons.files, color: theme.colors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      settings.proof
                          ? t.booklet.proof
                          : file.parts.length == 1
                          ? file.name
                          : '${file.name}  +${file.parts.length - 1}',
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: theme.typography.body.md.copyWith(fontWeight: .w600),
                    ),
                    DefaultTextStyle(
                      style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
                      child: Wrap(
                        spacing: 16,
                        children: [
                          Text(t.booklet.pages(n: plan.count + padding)),
                          if (blanks > 0) Text(t.booklet.blanks(n: blanks)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              FButton.icon(
                semanticsLabel: t.booklet.close,
                variant: .ghost,
                onPress: ref.read(sourceProvider.notifier).close,
                child: const Icon(FLucideIcons.x),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!settings.proof) ...[
            _Segments<ViewMode>(
              values: {
                ViewMode.sheets: t.booklet.prints,
                ViewMode.reading: t.booklet.read,
                ViewMode.pages: t.booklet.files,
              },
              current: settings.view,
              onChange: (v) => ref.read(settingsProvider.notifier).update(view: v),
            ),
            const SizedBox(height: 12),
          ],
          if (file.loading)
            const Expanded(child: Center(child: FCircularProgress()))
          else if (pages)
            Flexible(child: Sources(source: file))
          else if (plan.valid) ...[
            Expanded(child: _Side(plan: plan)),
            const SizedBox(height: 12),
            _Navigation(plan: plan),
          ] else
            Expanded(
              child: Center(child: Text(!file.valid ? t.booklet.badRange : t.booklet.invalid, textAlign: .center)),
            ),
        ],
      ),
    );
  }
}

/// Equally weighted short options with a highlighted selection.
class _Segments<T> extends StatelessWidget {
  /// Options in visual order.
  final Map<T, String> values;

  /// Selected option.
  final T current;

  /// Selects another option.
  final ValueChanged<T> onChange;

  /// Creates one compact control.
  const _Segments({required this.values, required this.current, required this.onChange});

  @override
  Widget build(BuildContext context) => Row(
    spacing: 4,
    children: [
      for (final MapEntry<T, String> item in values.entries)
        Expanded(
          child: Semantics(
            selected: current == item.key,
            child: FButton(
              variant: current == item.key ? .secondary : .ghost,
              size: .sm,
              onPress: () => onChange(item.key),
              child: ButtonLabel(item.value, scaleDown: true),
            ),
          ),
        ),
    ],
  );
}

/// The displayed numbers follow the same physical cell order as the preview.
class _Side extends ConsumerWidget {
  /// Selected sheet and source positions.
  final Plan plan;

  /// Creates a constrained preview.
  const _Side({required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FThemeData theme = context.theme;
    final Layout layout = plan.layout;
    final Face face = plan.faces[plan.index];
    final AsyncValue<Uint8List?> preview = ref.watch(previewProvider);
    final int columns = plan.reading ? face.cells.length : layout.mode.columns;
    final int rows = plan.reading ? 1 : layout.mode.rows;
    final Iterable<Cell> cells = layout.rotate && face.back ? face.cells.reversed : face.cells;
    final List<String> numbers = [
      for (final Cell cell in cells)
        if (cell.number case final int n when plan.settings.proof || plan.source.pages[n - 1] != null)
          '$n'
        else if (cell.unused)
          ''
        else
          t.booklet.blank,
    ];
    final double ratio = layout.pageWidth * columns / (layout.pageHeight * rows);
    return Container(
      padding: const .fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(color: theme.colors.muted, borderRadius: .circular(12)),
      child: LayoutBuilder(
        builder: (context, bounds) {
          const double rowHeight = 24;
          final double width = ((bounds.maxHeight - 8 - rows * rowHeight) * ratio).clamp(0, bounds.maxWidth);
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: switch (preview) {
                    AsyncData(:final Uint8List value) => AspectRatio(
                      aspectRatio: ratio,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          boxShadow: [BoxShadow(color: Color(0x33000000), offset: Offset(0, 4), blurRadius: 9)],
                        ),
                        child: Stack(
                          fit: .expand,
                          children: [
                            Image.memory(value, fit: .fill, excludeFromSemantics: true),
                            for (int i = 1; i < columns; i++)
                              Align(
                                alignment: Alignment(2 * i / columns - 1, 0),
                                child: Container(width: 1, color: const Color(0x33000000)),
                              ),
                            if (rows > 1) Center(child: Container(height: 1, color: const Color(0x33000000))),
                            if (plan.reading && columns > 1)
                              Center(
                                child: Container(
                                  width: 20,
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [Color(0x00000000), Color(0x26000000), Color(0x00000000)],
                                    ),
                                  ),
                                ),
                              ),
                            DecoratedBox(
                              decoration: BoxDecoration(border: Border.all(color: const Color(0x1affffff))),
                            ),
                          ],
                        ),
                      ),
                    ),
                    AsyncError() => Text(t.booklet.previewError),
                    _ => const FCircularProgress(),
                  },
                ),
              ),
              const SizedBox(height: 8),
              for (int row = 0; row < rows; row++)
                SizedBox(
                  width: width,
                  height: rowHeight,
                  child: Row(
                    children: [
                      for (final String n in numbers.skip(row * columns).take(columns))
                        Expanded(
                          child: Center(
                            child: FittedBox(
                              fit: .scaleDown,
                              child: Text(
                                n,
                                style: theme.typography.body.sm.copyWith(
                                  color: theme.colors.mutedForeground,
                                  fontWeight: .w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Preserves the selected side while moving between printer sheets.
class _Navigation extends ConsumerWidget {
  /// The preview being navigated.
  final Plan plan;

  /// Creates the sheet and side selectors.
  const _Navigation({required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SettingsController controller = ref.read(settingsProvider.notifier);
    final int index = plan.index;
    final int step = plan.sides;
    final int number = index ~/ step;
    final int total = plan.faces.length ~/ step;
    final Set<int> groups = {for (final Cell c in plan.faces[index].cells) c.signature};
    final Widget pager = Row(
      children: [
        FButton.icon(
          semanticsLabel: t.booklet.previous,
          variant: .ghost,
          onPress: number > 0 ? () => controller.update(index: index - step) : null,
          child: const Icon(FLucideIcons.chevronLeft),
        ),
        Expanded(
          child: Column(
            mainAxisSize: .min,
            children: [
              FittedBox(
                fit: .scaleDown,
                child: Text(
                  plan.reading
                      ? t.booklet.spread(n: number + 1, total: total)
                      : t.booklet.sheet(n: number + 1, total: total),
                ),
              ),
              if (plan.groups > 1 && !plan.layout.zine)
                FittedBox(
                  fit: .scaleDown,
                  child: Text(
                    t.booklet.signature(n: (groups.toList()..sort()).join(' · ')),
                    style: context.theme.typography.body.xs,
                  ),
                ),
            ],
          ),
        ),
        FButton.icon(
          semanticsLabel: t.booklet.next,
          variant: .ghost,
          onPress: number + 1 < total ? () => controller.update(index: index + step) : null,
          child: const Icon(FLucideIcons.chevronRight),
        ),
      ],
    );
    if (step == 1) return pager;
    final Widget sides = _Segments<bool>(
      values: {false: t.booklet.front, true: t.booklet.back},
      current: index.isOdd,
      onChange: (back) => controller.update(index: number * 2 + (back ? 1 : 0)),
    );
    return LayoutBuilder(
      builder: (context, bounds) => bounds.maxWidth < 430
          ? Column(children: [pager, sides])
          : Row(
              children: [
                Expanded(child: pager),
                const SizedBox(width: 18),
                Expanded(child: sides),
              ],
            ),
    );
  }
}
