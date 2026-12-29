import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_convert/application/batch.dart';
import 'package:focale_convert/conversion/formats.dart';
import 'package:focale_convert/conversion/inspection.dart';
import 'package:focale_convert/i18n/strings.g.dart';
import 'package:focale_convert/shared/button_label.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

/// Resolves actionable file and queue errors in the current locale.
String _message(Problem issue) => switch (issue) {
  .limit => t.converter.limit,
  .output => t.converter.outputLimit,
  .unsupported => t.converter.unsupported,
  .trace => t.converter.emptyTrace,
  .archive => t.converter.archiveError,
  .edit => t.converter.editError,
};

/// Formats binary file sizes to match the announced limits.
String _size(int bytes) {
  final bool small = bytes < 1048576;
  final String localized = NumberFormat(
    '0.0',
    LocaleSettings.currentLocale.languageTag,
  ).format(bytes / (small ? 1024 : 1048576));
  return small ? t.converter.small(value: localized) : t.converter.size(value: localized);
}

/// Below this width the preview sits above the export settings.
const double _stackedWidth = 760;

/// Shows the conversion settings alongside, or below, a scrollable queue.
class Workspace extends ConsumerWidget {
  /// Creates the workspace in the page's bounded Flutter host.
  const Workspace({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Batch batch = ref.watch(batchProvider);
    final FThemeData theme = context.theme;
    if (batch.files.isEmpty) return const SizedBox.shrink();
    final Entry? single = batch.files.singleOrNull;
    final AsyncValue<Uint8List?>? preview;
    if (single == null || batch.warning != null) {
      preview = null;
    } else if (single.lacksComposite) {
      preview = const AsyncData(null);
    } else if (single.problem != null) {
      preview = null;
    } else {
      preview = ref.watch(previewProvider((single.source, single.product)));
    }
    final bool unavailable = preview != null && !preview.isLoading && preview.value == null;
    final Widget files = _Queue(batch: batch, preview: preview);
    final Widget settings = _Settings(batch: batch, previewUnavailable: unavailable);
    return ColoredBox(
      color: theme.colors.background,
      child: DefaultTextStyle(
        style: theme.typography.body.sm.copyWith(color: theme.colors.foreground),
        child: LayoutBuilder(
          builder: (context, bounds) {
            return bounds.maxWidth >= _stackedWidth
                ? Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(child: files),
                      SizedBox(width: 426, child: settings),
                    ],
                  )
                : Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(child: files),
                      SizedBox(height: 408, child: settings),
                    ],
                  );
          },
        ),
      ),
    );
  }
}

/// Lists the original names and the outputs without decoding files during build.
class _Queue extends ConsumerWidget {
  /// The revision displayed in the file list.
  final Batch batch;

  /// Only a single selected file has a preview area.
  final AsyncValue<Uint8List?>? preview;

  /// Creates a panel with file selection and removal actions.
  const _Queue({required this.batch, required this.preview});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BatchController controller = ref.read(batchProvider.notifier);
    final bool busy = batch.working != null;
    final FThemeData theme = context.theme;
    return Padding(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              final VoidCallback add = ref.read(hostProvider).choose;
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      '${t.converter.files} (${batch.files.length})',
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: theme.typography.body.md.copyWith(fontWeight: .w600),
                    ),
                  ),
                  if (bounds.maxWidth < 310)
                    FButton.icon(
                      semanticsLabel: t.converter.add,
                      variant: .outline,
                      onPress: add,
                      child: const Icon(FLucideIcons.plus),
                    )
                  else
                    FButton(
                      variant: .outline,
                      mainAxisSize: .min,
                      size: .sm,
                      onPress: add,
                      prefix: const Icon(FLucideIcons.plus),
                      child: Text(t.converter.add),
                    ),
                  const SizedBox(width: 6),
                  FButton.icon(
                    semanticsLabel: t.converter.clear,
                    variant: .ghost,
                    onPress: busy ? null : () => controller.remove(),
                    child: const Icon(FLucideIcons.trash2),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          if (batch.warning case final Problem warning)
            Text(_message(warning), style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
          if (preview case final AsyncValue<Uint8List?> state) ...[
            _FileRow(index: 0, entry: batch.files.single, active: busy, busy: busy),
            Expanded(
              child: _Preview(entry: batch.files.single, preview: state),
            ),
          ] else
            Expanded(
              child: ListView.builder(
                itemCount: batch.files.length,
                itemBuilder: (context, index) =>
                    _FileRow(index: index, entry: batch.files[index], active: batch.working == index, busy: busy),
              ),
            ),
        ],
      ),
    );
  }
}

/// Displays a bounded copy of the input, then the actual converted result.
class _Preview extends StatelessWidget {
  /// File to display, with optional converted content.
  final Entry entry;

  /// Current result of the bounded preview decoder.
  final AsyncValue<Uint8List?> preview;

  /// Creates a preview for a single-file queue.
  const _Preview({required this.entry, required this.preview});

  @override
  Widget build(BuildContext context) {
    if (preview.value case final Uint8List bytes) {
      return Padding(
        padding: const .only(top: 8),
        child: Center(
          child: ClipRRect(
            borderRadius: .circular(10),
            child: ColoredBox(
              color: context.theme.colors.foreground,
              child: Image.memory(bytes, fit: .contain, excludeFromSemantics: true),
            ),
          ),
        ),
      );
    }
    if (preview.isLoading) return const Center(child: FCircularProgress(size: .xl));
    final FThemeData theme = context.theme;
    final bool compact = MediaQuery.sizeOf(context).width < _stackedWidth;
    final String? reason = entry.lacksComposite
        ? t.converter.missingComposite
        : entry.exceedsPreviewLimit
        ? t.converter.previewLimit(size: t.converter.size(value: maxPreviewBytes ~/ 1048576))
        : null;
    return Center(
      child: SingleChildScrollView(
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: .min,
            children: [
              Icon(FLucideIcons.imageOff, size: compact ? 26 : 36, color: theme.colors.mutedForeground),
              SizedBox(height: compact ? 6 : 10),
              Text(
                t.converter.noPreview,
                textAlign: .center,
                style: theme.typography.body.sm.copyWith(fontWeight: .w600, height: 1.25),
              ),
              if (reason != null) ...[
                const SizedBox(height: 4),
                Text(
                  reason,
                  textAlign: .center,
                  style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground, height: 1.25),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Displays the state and the individual download action for one source.
class _FileRow extends ConsumerWidget {
  /// Position in the batch.
  final int index;

  /// Current result or error.
  final Entry entry;

  /// Whether this file is currently being converted.
  final bool active;

  /// Whether changes to the queue are disabled.
  final bool busy;

  /// Creates a file summary.
  const _FileRow({required this.index, required this.entry, required this.active, required this.busy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FThemeData theme = context.theme;
    final Product? output = entry.product;
    final bool multiple = ref.watch(batchProvider.select((batch) => batch.files.length > 1));
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: Padding(
        padding: .symmetric(vertical: !multiple && MediaQuery.sizeOf(context).width < _stackedWidth ? 10 : 15),
        child: Row(
          children: [
            Icon(
              output != null
                  ? FLucideIcons.circleCheck
                  : entry.features.contains(SourceFeature.vector) || entry.features.contains(SourceFeature.artwork)
                  ? FLucideIcons.penTool
                  : FLucideIcons.fileImage,
              size: 24,
              color: theme.colors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    output == null ? entry.source.name : entry.name,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: theme.typography.body.sm.copyWith(fontWeight: .w600),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    [
                      _size(entry.source.size),
                      if (output != null) '→  ${_size(output.bytes.length)}',
                      if (output != null && output.width > 0 && MediaQuery.sizeOf(context).width > 550)
                        '·  ${output.width} × ${output.height}',
                    ].join('  '),
                    style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground, height: 1.35),
                  ),
                  if (active) ...[
                    const SizedBox(height: 6),
                    FProgress(semanticsLabel: t.converter.converting),
                  ] else if (entry.lacksComposite) ...[
                    if (multiple)
                      Text(
                        t.converter.missingComposite,
                        style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground),
                      ),
                  ] else if (entry.problem case final Problem problem)
                    Text(_message(problem), style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
                ],
              ),
            ),
            if (multiple && (output != null || entry.lacksComposite) && entry.source.edit != null)
              FButton.icon(
                semanticsLabel: '${t.converter.edit} · ${entry.source.name}',
                variant: .ghost,
                onPress: busy ? null : () => ref.read(batchProvider.notifier).edit(entry.source),
                child: const Icon(FLucideIcons.pencil),
              ),
            if (output != null && multiple)
              FButton.icon(
                semanticsLabel: '${t.converter.save} ${entry.name}',
                variant: .ghost,
                onPress: () => ref.read(hostProvider).download(entry.name, output.bytes),
                child: const Icon(FLucideIcons.download),
              ),
            FButton.icon(
              semanticsLabel: t.converter.remove(file: entry.source.name),
              variant: .ghost,
              onPress: busy ? null : () => ref.read(batchProvider.notifier).remove(index),
              child: const Icon(FLucideIcons.x),
            ),
          ],
        ),
      ),
    );
  }
}

/// Offers a compact format grid with controls specific to the requested export.
class _Settings extends ConsumerWidget {
  /// The revision whose settings are edited.
  final Batch batch;

  /// Lets the user send the original to Focale even before conversion.
  final bool previewUnavailable;

  /// Creates the output panel.
  const _Settings({required this.batch, required this.previewUnavailable});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FThemeData theme = context.theme;
    final BatchController controller = ref.read(batchProvider.notifier);
    final Entry? single = batch.files.singleOrNull;
    final OutputFormat format = batch.settings.format;
    final bool busy = batch.working != null;
    final Set<SourceFeature> features = {for (final entry in batch.convertible) ...entry.features};
    final bool trace =
        format.vector &&
        batch.convertible.any(
          (entry) =>
              format == .fvector ||
              !entry.features.contains(SourceFeature.vector) && !entry.features.contains(SourceFeature.artwork),
        );
    final bool quality =
        format.quality &&
        (format != .webp || batch.convertible.any((entry) => !entry.features.contains(SourceFeature.animated)));
    final int value = trace ? batch.settings.threshold : batch.settings.quality;
    final int scale = trace ? 254 : 100;
    final List<String> hints = [
      if (features.contains(SourceFeature.photoshop)) t.converter.photoshop,
      if (features.contains(SourceFeature.page)) t.converter.firstPage,
      if (features.any(
            const {
              SourceFeature.photoshop,
              SourceFeature.photoshopLayers,
              SourceFeature.layers,
              SourceFeature.artwork,
              SourceFeature.vector,
              SourceFeature.page,
            }.contains,
          ) &&
          const {
            OutputFormat.psd,
            OutputFormat.psb,
            OutputFormat.xcf,
            OutputFormat.focale,
            OutputFormat.pdf,
          }.contains(format))
        t.converter.flatten,
      if (features.contains(SourceFeature.photoshopLayers) || features.contains(SourceFeature.layers))
        t.converter.photoshopLayers,
      if (features.contains(SourceFeature.animated) && !format.animation) t.converter.animation,
      if (!format.vector && features.contains(SourceFeature.highDepth)) t.converter.depth,
      if (features.contains(SourceFeature.metadata)) t.converter.metadata,
      if (format == OutputFormat.jpg && features.contains(SourceFeature.transparency)) t.converter.transparent,
      if (trace) t.converter.trace,
      if (format.vector && format != .fvector && features.contains(SourceFeature.vector)) t.converter.preserve,
      if (format.iconLimit case final int limit when batch.convertible.isNotEmpty) t.converter.icon(limit: limit),
    ];
    return ColoredBox(
      color: theme.colors.muted,
      child: Padding(
        padding: const .all(18),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    Text(t.converter.format, style: theme.typography.body.md.copyWith(fontWeight: .w600)),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, bounds) {
                        final int columns = bounds.maxWidth >= 300 ? 4 : 3;
                        return Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final OutputFormat option in OutputFormat.values)
                              SizedBox(
                                width: (bounds.maxWidth - (columns - 1) * 6) / columns,
                                child: FButton(
                                  variant: option == format ? FButtonVariant.primary : FButtonVariant.outline,
                                  selected: option == format,
                                  size: .sm,
                                  onPress: busy ? null : () => controller.configure(format: option),
                                  child: ButtonLabel(option.shortLabel, scaleDown: true),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    if (trace || quality) ...[
                      Row(
                        children: [
                          Expanded(child: Text(trace ? t.converter.threshold : t.converter.quality)),
                          Text('$value${trace ? '' : ' %'}'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FSlider(
                        key: ValueKey(trace),
                        enabled: !busy,
                        control: .liftedContinuous(
                          value: FSliderValue(max: value / scale),
                          onChange: (v) {
                            final int next = (v.max * scale).round().clamp(1, scale);
                            if (trace) {
                              controller.configure(threshold: next);
                            } else {
                              controller.configure(quality: next);
                            }
                          },
                        ),
                        tooltipBuilder: (control, v) => Text('${(v * scale).round()}'),
                      ),
                    ],
                    for (final String hint in hints)
                      Padding(
                        padding: const .only(top: 8),
                        child: Text(
                          hint,
                          style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground, height: 1.42),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (single != null &&
                single.source.edit != null &&
                (previewUnavailable ||
                    single.lacksComposite ||
                    single.problem == Problem.unsupported ||
                    single.product != null)) ...[
              FButton(
                variant: .outline,
                prefix: const Icon(FLucideIcons.pencil),
                onPress: busy ? null : () => controller.edit(single.source),
                child: ButtonLabel(t.converter.edit),
              ),
              const SizedBox(height: 8),
            ],
            _Action(batch: batch),
          ],
        ),
      ),
    );
  }
}

/// Uses the same primary location for conversion and downloading.
class _Action extends ConsumerWidget {
  /// Queue progress shown by the primary button.
  final Batch batch;

  /// Creates an action with a live progress announcement.
  const _Action({required this.batch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BatchController controller = ref.read(batchProvider.notifier);
    final int count = batch.results.length;
    final bool pending = batch.convertible.any((entry) => entry.product == null);
    if (batch.working case final int index) {
      final bool packing = index == batch.files.length;
      return Semantics(
        liveRegion: true,
        child: FButton(
          onPress: packing ? null : controller.cancel,
          child: ButtonLabel(packing ? t.converter.converting : t.converter.cancel),
        ),
      );
    }
    if (!pending && count > 0) {
      return FButton(
        prefix: const Icon(FLucideIcons.download),
        onPress: controller.download,
        child: ButtonLabel(count > 1 ? t.converter.archive : t.converter.save),
      );
    }
    return FButton(
      prefix: const Icon(FLucideIcons.arrowRightLeft),
      onPress: batch.files.any((entry) => entry.canAttempt) ? controller.run : null,
      child: ButtonLabel(t.converter.convert),
    );
  }
}
