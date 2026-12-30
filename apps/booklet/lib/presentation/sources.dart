import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_tools/files.dart';
import 'package:focale_tools/shared/button_label.dart';
import 'package:forui/forui.dart';

/// Edits one source at a time so long collections still fit a narrow screen.
class Sources extends ConsumerStatefulWidget {
  /// All documents in reading order.
  final Source source;

  /// Creates the document editor.
  const Sources({super.key, required this.source});

  @override
  ConsumerState<Sources> createState() => _SourcesState();
}

/// Tracks the selected source by identity across reordering.
class _SourcesState extends ConsumerState<Sources> {
  /// Selected file, defaulting to the first in the collection.
  int? _active;

  @override
  Widget build(BuildContext context) {
    final SourceController controller = ref.read(sourceProvider.notifier);
    final Source source = widget.source;
    final List<Part> parts = source.parts;
    final int index = parts.indexWhere((part) => part.id == _active).clamp(0, parts.length - 1);
    final Part part = parts[index];
    final FThemeData theme = context.theme;
    void move(int next) {
      setState(() => _active = part.id);
      controller.move(index, next);
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (source.failed) Padding(padding: const .only(bottom: 12), child: Text(t.booklet.failed)),
          if (parts.length > 1) ...[
            FSelect<int>(
              label: Text(t.booklet.file(n: index + 1, total: parts.length)),
              items: {for (final (int i, Part file) in parts.indexed) '${i + 1} · ${file.name}': file.id},
              control: .lifted(value: part.id, onChange: (v) => setState(() => _active = v)),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              Expanded(
                child: FButton(
                  variant: .outline,
                  size: .sm,
                  onPress: parts.length < maxFiles ? ref.read(hostProvider).choose : null,
                  prefix: const Icon(FLucideIcons.plus),
                  child: ButtonLabel(t.booklet.add, scaleDown: true),
                ),
              ),
              if (parts.length > 1) ...[
                FButton.icon(
                  variant: .ghost,
                  semanticsLabel: t.booklet.earlier,
                  onPress: index > 0 ? () => move(index - 1) : null,
                  child: const Icon(FLucideIcons.arrowUp),
                ),
                FButton.icon(
                  variant: .ghost,
                  semanticsLabel: t.booklet.later,
                  onPress: index + 1 < parts.length ? () => move(index + 1) : null,
                  child: const Icon(FLucideIcons.arrowDown),
                ),
                FButton.icon(
                  variant: .ghost,
                  semanticsLabel: t.booklet.remove,
                  onPress: () => controller.remove(index),
                  child: const Icon(FLucideIcons.trash2),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          FTextField(
            key: ValueKey(part.id),
            label: Text(t.booklet.range),
            hint: '1–${part.info.pages}',
            inputFormatters: [LengthLimitingTextInputFormatter(8192)],
            control: .managed(
              initial: TextEditingValue(text: part.range),
              onChange: (v) {
                if (v.text != part.range) controller.edit(index, v.text);
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            source.valid ? t.booklet.hint : t.booklet.badRange,
            style: theme.typography.body.xs.copyWith(
              color: source.valid ? theme.colors.mutedForeground : theme.colors.destructive,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: parts.length > 1 ? 384 : 564),
              child: _Thumbnails(key: ValueKey('thumbnails-${part.id}'), part: part),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a small contact sheet, keeping memory usage independent of page count.
class _Thumbnails extends ConsumerStatefulWidget {
  /// Original PDF whose pages are shown.
  final Part part;

  /// Starts at the beginning for each new original.
  const _Thumbnails({super.key, required this.part});

  @override
  ConsumerState<_Thumbnails> createState() => _ThumbnailsState();
}

/// One request renders four neighbouring thumbnails.
class _ThumbnailsState extends ConsumerState<_Thumbnails> {
  /// Zero-based index of the first visible original.
  int _start = 0;

  @override
  Widget build(BuildContext context) {
    final Part part = widget.part;
    final int end = (_start + 4).clamp(0, part.info.pages);
    final FThemeData theme = context.theme;
    final AsyncValue<Uint8List> result = ref.watch(thumbnailsProvider((part.id, _start)));
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 297 / 105,
          child: switch (result) {
            AsyncData(:final value) => Stack(
              fit: .expand,
              children: [
                Image.memory(value, fit: .fill, excludeFromSemantics: true),
                Row(
                  children: [
                    for (int i = _start; i < _start + 4; i++)
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: i >= end
                                ? theme.colors.background
                                : part.selection?.contains(i + 1) == true
                                ? null
                                : const Color(0xaa101828),
                            border: Border.symmetric(vertical: BorderSide(color: theme.colors.background, width: 3)),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            AsyncError() => Center(child: Text(t.booklet.previewError)),
            _ => const Center(child: FCircularProgress()),
          },
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (int i = _start; i < _start + 4; i++)
              Expanded(
                child: Text(
                  i < end ? '${i + 1}' : '',
                  textAlign: .center,
                  style: theme.typography.body.sm.copyWith(
                    color: part.selection?.contains(i + 1) == true
                        ? theme.colors.primary
                        : theme.colors.mutedForeground,
                  ),
                ),
              ),
          ],
        ),
        if (part.info.pages > 4)
          Row(
            mainAxisAlignment: .spaceBetween,
            children: [
              FButton.icon(
                variant: .ghost,
                semanticsLabel: t.booklet.previous,
                onPress: _start > 0 ? () => setState(() => _start -= 4) : null,
                child: const Icon(FLucideIcons.chevronLeft),
              ),
              Text('${_start + 1}–$end / ${part.info.pages}'),
              FButton.icon(
                variant: .ghost,
                semanticsLabel: t.booklet.next,
                onPress: end < part.info.pages ? () => setState(() => _start += 4) : null,
                child: const Icon(FLucideIcons.chevronRight),
              ),
            ],
          ),
      ],
    );
  }
}
