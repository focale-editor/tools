import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_compress/application/batch.dart';
import 'package:focale_compress/domain/compression.dart';
import 'package:focale_compress/i18n/strings.g.dart';
import 'package:focale_compress/presentation/comparison.dart';
import 'package:focale_raster/codec.dart';
import 'package:focale_tools/labels.dart';
import 'package:focale_tools/shared/button_label.dart';
import 'package:focale_tools/workspace.dart';
import 'package:forui/forui.dart';

/// Shows localized, actionable errors at the scope of the affected file.
String _message(Problem issue) => switch (issue) {
  .limit => t.images.limit,
  .unsupported => t.images.unsupported,
  .animated => t.compress.animated,
  .outputLimit => t.images.outputLimit,
  .archive => t.images.archiveError,
};

/// Formats exposed by the compression service.
String _label(StillFormat format) => switch (format) {
  .jpg => 'JPEG',
  .webp => 'WebP',
  _ => format.name.toUpperCase(),
};

/// Adapts the shared tool layout to the comparison and compression settings.
class Workspace extends ConsumerWidget {
  /// Creates the workspace in the page's bounded Flutter host.
  const Workspace({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Batch batch = ref.watch(batchProvider);
    if (batch.files.isEmpty) return const SizedBox.shrink();
    return ToolWorkspace(
      preview: _Preview(batch: batch),
      settings: _Settings(batch: batch),
      panelHeight: 435,
    );
  }
}

/// One source is decoded for comparison at a time, including in a batch.
class _Preview extends ConsumerWidget {
  /// Revision whose selected file is displayed.
  final Batch batch;

  /// Creates the comparison and the batch navigation.
  const _Preview({required this.batch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BatchController controller = ref.read(batchProvider.notifier);
    final Entry active = batch.active;
    final FThemeData theme = context.theme;
    final int count = batch.files.length;
    return Padding(
      padding: const .fromLTRB(16, 12, 16, 2),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          FileToolbar(
            title: active.source.name,
            addLabel: t.images.add,
            clearLabel: t.images.clear,
            onAdd: batch.packing ? null : ref.read(hostProvider).choose,
            onClear: batch.packing ? null : () => controller.remove(all: true),
          ),
          const SizedBox(height: 10),
          if (count > 1)
            Row(
              children: [
                FButton.icon(
                  semanticsLabel: t.compress.previous,
                  variant: .ghost,
                  onPress: batch.packing ? null : () => controller.select((batch.selected - 1) % count),
                  child: const Icon(FLucideIcons.chevronLeft),
                ),
                Text('${batch.selected + 1} / $count'),
                FButton.icon(
                  semanticsLabel: t.compress.next,
                  variant: .ghost,
                  onPress: batch.packing ? null : () => controller.select((batch.selected + 1) % count),
                  child: const Icon(FLucideIcons.chevronRight),
                ),
                const Spacer(),
                FButton.icon(
                  semanticsLabel: t.images.save,
                  variant: .ghost,
                  onPress: batch.busy || batch.packing || active.result == null
                      ? null
                      : () => controller.save(selectedOnly: true),
                  child: const Icon(FLucideIcons.download),
                ),
                FButton.icon(
                  semanticsLabel: t.images.remove(file: active.source.name),
                  variant: .ghost,
                  onPress: batch.packing ? null : () => controller.remove(),
                  child: const Icon(FLucideIcons.x),
                ),
              ],
            ),
          if (batch.warning case final Problem problem)
            Text(_message(problem), style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
          Expanded(
            child: active.problem != null
                ? Center(child: Text(_message(active.problem!), textAlign: .center))
                : !batch.valid
                ? Center(child: Text(t.compress.invalid))
                : !batch.busy && active.result == null
                ? Center(child: Text(t.compress.resume))
                : Comparison(key: ObjectKey(active.source), source: active.source, result: active.result),
          ),
        ],
      ),
    );
  }
}

/// Output controls share the reduced palette and dimensions of Convert.
class _Settings extends ConsumerWidget {
  /// Revision whose options are edited.
  final Batch batch;

  /// Creates the output panel.
  const _Settings({required this.batch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BatchController controller = ref.read(batchProvider.notifier);
    final FThemeData theme = context.theme;
    final Options options = batch.options;
    final bool target = options.targetKib != null;
    final Result? result = batch.active.result;
    final bool png =
        options.format == StillFormat.png ||
        options.format == null && batch.files.any((file) => file.input == StillFormat.png);
    final bool otherFormats =
        !png ||
        options.format == null && batch.files.any((file) => file.input != null && file.input != StillFormat.png);
    final int ready = batch.ready.length;
    final bool pending = batch.files.any((entry) => entry.problem == null && entry.result == null);
    final bool missed =
        target && batch.ready.any((entry) => entry.result!.output.bytes.length > options.targetKib! * 1024);
    final List<String> hints = [
      if (missed) t.compress.missed,
      if (result?.original == true) t.compress.kept,
      if (result?.transparent == true) t.images.transparent,
      if (result?.metadata == true) t.images.metadata,
      if (result?.highDepth == true) t.images.depth,
    ];
    void change({int? quality, int? pngColors, bool? useTarget, int? size, bool? resize}) {
      controller.configure((
        format: options.format,
        quality: quality ?? options.quality,
        pngColors: pngColors == 0 ? null : pngColors ?? options.pngColors,
        targetKib: (useTarget ?? target) ? size ?? options.targetKib ?? 200 : null,
        resize: resize ?? options.resize,
      ));
    }

    return ToolPanel(
      controls: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            FSelect<String>(
              label: Text(t.images.format),
              items: {t.compress.same: 'same', for (final format in formats) _label(format): format.name},
              control: .lifted(
                value: options.format?.name ?? 'same',
                onChange: (value) {
                  if (value == null) return;
                  controller.configure((
                    format: StillFormat.values.asNameMap()[value],
                    quality: options.quality,
                    pngColors: options.pngColors,
                    targetKib: options.targetKib,
                    resize: options.resize,
                  ));
                },
              ),
            ),
            if (png) ...[
              const SizedBox(height: 12),
              FSelect<int>(
                // Refresh the displayed limit even if the numeric setting stayed the same.
                key: ValueKey(target),
                label: Text(t.compress.palette),
                description: options.pngColors == null ? null : Text(t.compress.paletteHint),
                items: {
                  t.compress.lossless: 0,
                  for (final size in paletteSizes) t.compress.colors(count: target ? '≤ $size' : size): size,
                },
                control: .lifted(
                  value: options.pngColors ?? 0,
                  onChange: (value) => change(pngColors: value),
                ),
              ),
            ],
            if (otherFormats && !target) ...[
              const SizedBox(height: 22),
              ValueSlider(
                label: t.images.quality,
                value: options.quality,
                onChanged: (value) => change(quality: value),
              ),
            ],
            const SizedBox(height: 12),
            FCheckbox(
              label: Text(t.compress.target),
              value: target,
              onChange: (value) => change(useTarget: value),
            ),
            if (target) ...[
              const SizedBox(height: 10),
              FTextField(
                hint: t.compress.target,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                suffixBuilder: (context, styles, child) => Padding(
                  padding: const .only(right: 12),
                  child: Text(
                    t.images.small(value: '').trim(),
                    style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground),
                  ),
                ),
                control: .managed(
                  initial: TextEditingValue(text: '${options.targetKib}'),
                  onChange: (value) => change(size: int.tryParse(value.text) ?? 0),
                ),
              ),
              const SizedBox(height: 12),
              FCheckbox(
                label: Text(t.compress.resize),
                value: options.resize,
                onChange: (value) => change(resize: value),
              ),
            ],
            for (final hint in hints)
              Padding(
                padding: const .only(top: 10),
                child: Text(
                  hint,
                  style: theme.typography.body.sm.copyWith(
                    color: hint == t.compress.missed ? theme.colors.foreground : theme.colors.mutedForeground,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        const SizedBox(height: 10),
        if (result != null) _Summary(batch: batch),
        const SizedBox(height: 16),
        if (batch.busy || batch.packing)
          FButton(
            onPress: batch.packing ? null : controller.cancel,
            prefix: const FCircularProgress(size: .sm),
            child: ButtonLabel(
              batch.packing ? t.compress.busy : '${t.images.cancel}  ·  $ready / ${batch.files.length}',
            ),
          )
        else if (pending && batch.valid)
          FButton(onPress: controller.resume, child: ButtonLabel(t.compress.resume))
        else
          FButton(
            onPress: ready == 0 || !batch.valid ? null : controller.save,
            prefix: const Icon(FLucideIcons.download),
            child: ButtonLabel(ready > 1 ? t.images.archive : t.images.save),
          ),
      ],
    );
  }
}

/// Actual file sizes and delta, including negative savings on format changes.
class _Summary extends StatelessWidget {
  /// Revision whose selected result is measured.
  final Batch batch;

  /// Creates the summary of a completed file.
  const _Summary({required this.batch});

  @override
  Widget build(BuildContext context) {
    final FThemeData theme = context.theme;
    final Result result = batch.active.result!;
    final Candidate output = result.output;
    final int source = batch.active.source.size;
    final int bytes = output.bytes.length;
    final int delta = ((bytes / source - 1) * 100).round();
    final List<String> detail = [
      _label(result.format),
      '${output.width} × ${output.height}',
      if (output.colors case final int colors when colors > 1) t.compress.colors(count: colors),
      if (batch.options.targetKib != null && output.quality != null) '${t.images.quality} ${output.quality} %',
    ];
    final int total = batch.ready.fold(0, (sum, item) => sum + item.result!.output.bytes.length);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(detail.join('  ·  '), style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground)),
          const SizedBox(height: 6),
          FittedBox(
            fit: .scaleDown,
            child: Row(
              children: [
                Text(
                  '${t.fileSize(source)} → ${t.fileSize(bytes)}',
                  style: theme.typography.body.lg.copyWith(fontWeight: .w600),
                ),
                const SizedBox(width: 12),
                Text(
                  '${delta > 0 ? '+' : ''}$delta %',
                  style: theme.typography.body.lg.copyWith(
                    fontWeight: .w600,
                    color: delta <= 0 ? theme.colors.primary : theme.colors.foreground,
                  ),
                ),
              ],
            ),
          ),
          if (batch.files.length > 1)
            Text('${t.compress.total}  ·  ${batch.ready.length} / ${batch.files.length}  ·  ${t.fileSize(total)}'),
        ],
      ),
    );
  }
}
