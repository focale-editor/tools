import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focale_booklet/application/session.dart';
import 'package:focale_booklet/domain/booklet.dart';
import 'package:focale_booklet/i18n/strings.g.dart';
import 'package:focale_booklet/shared/button_label.dart';
import 'package:forui/forui.dart';

/// Only one group of advanced options is visible at a time.
enum _Group { page, binding, print }

/// Keeps downloads accessible while the user adjusts the visible options.
class PrintSettings extends ConsumerStatefulWidget {
  /// Creates the compact print panel.
  const PrintSettings({super.key});
  @override
  ConsumerState<PrintSettings> createState() => _PrintSettingsState();
}

/// The expanded group is ephemeral, independent of persisted printer preferences.
class _PrintSettingsState extends ConsumerState<PrintSettings> {
  /// Advanced settings replace the basic panel until the user returns.
  bool _advanced = false;

  /// At most one accordion is open.
  _Group? _group = _Group.page;

  @override
  Widget build(BuildContext context) {
    final Plan plan = ref.watch(planProvider)!;
    final SettingsController controller = ref.read(settingsProvider.notifier);
    final FThemeData theme = context.theme;
    final AsyncValue<void> export = ref.watch(exportProvider);
    final bool proof = plan.settings.proof;
    return ColoredBox(
      color: theme.colors.muted,
      child: Padding(
        padding: const .all(18),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: _FitControls(
                onHeight: ref.read(hostProvider).fit,
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    if (!_advanced || proof) ...[
                      _Basics(plan: plan),
                      if (!proof) ...[
                        const SizedBox(height: 12),
                        FButton(
                          variant: .ghost,
                          mainAxisAlignment: .start,
                          prefix: Icon(
                            FLucideIcons.slidersHorizontal,
                            color: plan.layout.customized ? theme.colors.primary : null,
                          ),
                          suffix: const Icon(FLucideIcons.chevronRight),
                          onPress: () => setState(() => _advanced = true),
                          child: ButtonLabel(t.booklet.advanced),
                        ),
                      ],
                    ] else ...[
                      Row(
                        children: [
                          FButton(
                            variant: .ghost,
                            mainAxisSize: .min,
                            size: .sm,
                            prefix: const Icon(FLucideIcons.arrowLeft),
                            onPress: () => setState(() => _advanced = false),
                            child: Text(t.booklet.basics),
                          ),
                          Expanded(
                            child: Align(
                              alignment: .centerRight,
                              child: FButton(
                                size: .sm,
                                mainAxisSize: .min,
                                prefix: const Icon(FLucideIcons.rotateCcw),
                                variant: .ghost,
                                onPress: () {
                                  controller.reset();
                                  setState(() => _advanced = false);
                                },
                                child: ButtonLabel(t.booklet.reset, scaleDown: true),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final _Group group in _Group.values) ...[
                        FButton(
                          variant: group == _group ? .secondary : .ghost,
                          mainAxisAlignment: .spaceBetween,
                          onPress: () => setState(() => _group = _group == group ? null : group),
                          suffix: Icon(group == _group ? FLucideIcons.chevronUp : FLucideIcons.chevronDown),
                          child: ButtonLabel(switch (group) {
                            .page => t.booklet.adjust,
                            .binding => t.booklet.binding,
                            .print => t.booklet.mode,
                          }),
                        ),
                        if (group == _group)
                          Padding(
                            padding: const .symmetric(vertical: 12),
                            child: _Advanced(key: ValueKey(group), group: group, plan: plan),
                          ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        t.booklet.stored,
                        style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (plan.source.info!.annotations && !proof)
              Padding(
                padding: const .only(bottom: 10),
                child: Text(t.booklet.annotations, style: theme.typography.body.xs),
              ),
            if (export.hasError) Padding(padding: const .only(bottom: 10), child: Text(t.booklet.exportError)),
            if (!plan.valid && plan.source.valid && plan.settings.view == ViewMode.pages && !plan.source.loading)
              Padding(padding: const .only(bottom: 10), child: Text(t.booklet.invalid)),
            FButton(
              variant: .outline,
              onPress: export.isLoading || !proof && !plan.valid ? null : () => controller.update(proof: !proof),
              prefix: Icon(proof ? FLucideIcons.arrowLeft : FLucideIcons.printer),
              child: ButtonLabel(proof ? t.booklet.resume : t.booklet.proof),
            ),
            const SizedBox(height: 10),
            if (plan.manual && !plan.zip)
              const Row(
                spacing: 8,
                children: [
                  Expanded(child: _Download(output: .fronts)),
                  Expanded(child: _Download(output: .backs)),
                ],
              )
            else
              const _Download(output: .duplex),
          ],
        ),
      ),
    );
  }
}

/// One row for two related controls with equal weights.
class _Pair extends StatelessWidget {
  /// First field.
  final Widget left;

  /// Second field.
  final Widget right;

  /// Places related settings on a shared baseline.
  const _Pair(this.left, this.right);

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .start,
    spacing: 12,
    children: [
      Expanded(child: left),
      Expanded(child: right),
    ],
  );
}

/// The common paper, folding and duplex options.
class _Basics extends ConsumerWidget {
  /// Active print plan.
  final Plan plan;

  /// Creates the default display.
  const _Basics({required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Layout layout = plan.settings.layout;
    final SettingsController controller = ref.read(settingsProvider.notifier);
    final bool proof = plan.settings.proof;
    final bool four = layout.mode == Imposition.four;
    final FThemeData theme = context.theme;
    final TextStyle muted = theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Row(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Expanded(
              child: FSelect<Paper>(
                label: Text(t.booklet.paper),
                items: {for (final Paper paper in Paper.values) _paperLabel(paper, layout.mode): paper},
                control: .lifted(
                  value: layout.paper,
                  onChange: (v) => controller.update(layout: layout.copyWith(paper: v)),
                ),
              ),
            ),
            SizedBox(
              width: 108,
              child: _Number(
                label: t.booklet.margin,
                value: layout.margin,
                onChanged: (v) => controller.update(layout: layout.copyWith(margin: v)),
              ),
            ),
          ],
        ),
        if (layout.paper == Paper.custom) ...[
          const SizedBox(height: 12),
          _Pair(
            _Number(
              label: t.booklet.width,
              value: layout.customWidth,
              onChanged: (v) => controller.update(layout: layout.copyWith(customWidth: v)),
            ),
            _Number(
              label: t.booklet.height,
              value: layout.customHeight,
              onChanged: (v) => controller.update(layout: layout.copyWith(customHeight: v)),
            ),
          ),
        ],
        const SizedBox(height: 14),
        FSelect<Imposition>(
          label: Text(t.booklet.arrange),
          items: {
            for (final Imposition mode in Imposition.values)
              mode == Imposition.zine ? t.booklet.zine : t.booklet.perSide(n: mode.columns * mode.rows): mode,
          },
          control: .lifted(
            value: layout.mode,
            onChange: (v) => controller.update(layout: layout.copyWith(mode: v)),
          ),
        ),
        if (!layout.zine && !proof && plan.count > 4) ...[
          const SizedBox(height: 14),
          FSelect<int>(
            label: Text(t.booklet.fold),
            items: {
              t.booklet.whole: 0,
              for (int n = 1; n * 4 < plan.count; n++)
                if (layout.mode != Imposition.two)
                  t.booklet.pageLimit(n: n * 4): n
                else if (n == 1)
                  t.booklet.oneSheet: n
                else
                  t.booklet.sheets(n: n): n,
            },
            control: .lifted(
              value: layout.signature * 4 >= plan.count ? 0 : layout.signature,
              onChange: (v) => controller.update(layout: layout.copyWith(signature: v)),
            ),
          ),
        ],
        if (!layout.zine) ...[
          const SizedBox(height: 14),
          FSelect<bool>(
            label: Text(t.booklet.mode),
            items: {t.booklet.auto: false, t.booklet.manual: true},
            control: .lifted(
              value: plan.manual,
              onChange: (v) => controller.update(manual: v),
            ),
          ),
          const SizedBox(height: 10),
          if (plan.manual) ...[
            if (plan.valid && !proof && plan.multipleSheets)
              _Check(
                label: t.booklet.reverse,
                value: layout.reverse,
                onChanged: (v) => controller.update(layout: layout.copyWith(reverse: v)),
              ),
            _Check(
              label: t.booklet.rotate,
              value: layout.rotate,
              onChanged: (v) => controller.update(layout: layout.copyWith(rotate: v)),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            proof
                ? t.booklet.proofHelp
                : plan.manual
                ? t.booklet.manualHelp
                : four
                ? t.booklet.longEdge
                : t.booklet.autoHelp,
            style: muted,
          ),
        ],
        if (layout.mode != Imposition.two) ...[
          const SizedBox(height: 10),
          Text(
            layout.zine
                ? t.booklet.cutZine
                : four
                ? t.booklet.cut4
                : t.booklet.cut8,
            style: muted,
          ),
        ],
      ],
    );
  }

  /// Names the folded result only when the selected grid produces it.
  String _paperLabel(Paper paper, Imposition mode) {
    if (paper == Paper.custom) return t.booklet.custom;
    if (mode == Imposition.two && paper.folded.isNotEmpty) return '${paper.label} → ${paper.folded}';
    if (paper.label.startsWith('A')) {
      final int folded =
          int.parse(paper.label.substring(1)) +
          (mode == Imposition.four
              ? 2
              : mode == Imposition.two
              ? 1
              : 3);
      if (folded <= 10) return '${paper.label} → A$folded';
    }
    return paper.label;
  }
}

/// Contextual controls for the selected group.
class _Advanced extends ConsumerWidget {
  /// Active print plan.
  final Plan plan;

  /// Expanded group.
  final _Group group;

  /// Shows the controls that apply to the selected imposition.
  const _Advanced({super.key, required this.group, required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Layout l = plan.layout;
    void change(Layout next) => ref.read(settingsProvider.notifier).update(layout: next);
    final bool multiple = !l.zine && l.signature > 0 && l.signature * 4 < plan.count;
    return Column(
      crossAxisAlignment: .stretch,
      children: switch (group) {
        .page => [
          _Pair(
            _Number(
              label: t.booklet.scale,
              value: l.scale,
              onChanged: (v) => change(l.copyWith(scale: v)),
            ),
            FSelect<int>(
              label: Text(t.booklet.rotation),
              items: {
                for (final int angle in [0, 90, 180, 270]) '$angle°': angle,
              },
              control: .lifted(
                value: l.rotation,
                onChange: (v) => change(l.copyWith(rotation: v)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Pair(
            _Number(
              label: t.booklet.shiftX,
              value: l.offsetX,
              signed: true,
              onChanged: (v) => change(l.copyWith(offsetX: v)),
            ),
            _Number(
              label: t.booklet.shiftY,
              value: l.offsetY,
              signed: true,
              onChanged: (v) => change(l.copyWith(offsetY: v)),
            ),
          ),
          const SizedBox(height: 12),
          _Check(
            label: t.booklet.inside,
            value: l.independent,
            onChanged: (v) => change(l.copyWith(independent: v, gutter: l.margin)),
          ),
          if (l.independent)
            _Number(
              label: t.booklet.inner,
              value: l.gutter,
              onChanged: (v) => change(l.copyWith(gutter: v)),
            ),
        ],
        .binding => [
          _Check(
            label: t.booklet.right,
            value: l.rightBound,
            onChanged: (v) => change(l.copyWith(rightBound: v)),
          ),
          if (!l.zine) ...[
            if (plan.canBalance)
              _Check(
                label: t.booklet.balance,
                value: l.balanced,
                onChanged: (v) => change(l.copyWith(balanced: v)),
              ),
            const SizedBox(height: 12),
            FSelect<int>(
              label: Text(t.booklet.holes),
              items: {'—': 0, for (int n = 2; n <= 12; n++) '$n': n},
              control: .lifted(
                value: l.holes,
                onChange: (v) => change(l.copyWith(holes: v)),
              ),
            ),
            if (plan.count > 4 && l.signature != 1) ...[
              const SizedBox(height: 12),
              _Number(
                label: t.booklet.creep,
                value: l.creep,
                onChanged: (v) => change(l.copyWith(creep: v)),
              ),
              const SizedBox(height: 6),
              Text(
                t.booklet.creepHelp,
                style: context.theme.typography.body.xs.copyWith(color: context.theme.colors.mutedForeground),
              ),
            ],
          ],
        ],
        .print => [
          _Check(
            label: t.booklet.marks,
            value: l.marks,
            onChanged: (v) => change(l.copyWith(marks: v)),
          ),
          _Check(
            label: t.booklet.numbers,
            value: l.numbered,
            onChanged: (v) => change(l.copyWith(numbered: v)),
          ),
          if (multiple)
            _Check(
              label: t.booklet.split,
              value: l.split,
              onChanged: (v) => change(l.copyWith(split: v)),
            ),
        ],
      },
    );
  }
}

/// Lets the page grow for extra options, long translations and print instructions.
///
/// The scroll view remains usable while the browser resizes the Flutter host.
class _FitControls extends StatelessWidget {
  /// Receives the minimum height of the entire embedded view.
  final ValueChanged<int> onHeight;

  /// Unconstrained control column.
  final Widget child;

  /// Measures the actual controls instead of guessing the height of each row.
  const _FitControls({required this.onHeight, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final double fixed = MediaQuery.sizeOf(context).height - bounds.maxHeight;
      return SingleChildScrollView(
        child: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              if (context.size case final Size size) {
                onHeight((fixed + size.height).ceil());
              }
            });
            return child;
          },
        ),
      );
    },
  );
}

/// Integer field shared by margins and custom paper dimensions.
class _Number extends StatelessWidget {
  /// Accessible label including the unit.
  final String label;

  /// Initial value in millimetres.
  final int value;

  /// Publishes an invalid value until an empty field is filled.
  final ValueChanged<int> onChanged;

  /// Allow negative offsets to move artwork up or left.
  final bool signed;

  /// Creates a numeric field.
  const _Number({this.signed = false, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => FTextField(
    label: Text(label),
    keyboardType: TextInputType.numberWithOptions(signed: signed),
    inputFormatters: [
      if (signed)
        TextInputFormatter.withFunction((old, next) => RegExp(r'^-?\d{0,4}$').hasMatch(next.text) ? next : old)
      else ...[
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
    ],
    control: .managed(
      initial: TextEditingValue(text: value == -10000 ? '' : '$value'),
      onChange: (v) {
        final int parsed = int.tryParse(v.text) ?? -10000;
        if (parsed != value) onChanged(parsed);
      },
    ),
  );
}

/// Consistent checkboxes with a generous activation area.
class _Check extends StatelessWidget {
  /// Printed option name.
  final String label;

  /// Current option state.
  final bool value;

  /// Updates the active print settings.
  final ValueChanged<bool> onChanged;

  /// Creates a labelled checkbox.
  const _Check({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 34),
    child: FCheckbox(label: Text(label), value: value, onChange: onChanged),
  );
}

/// One download button per printer pass.
class _Download extends ConsumerWidget {
  /// Both sides together, fronts only or backs only.
  final Output output;

  /// Creates a localized download action.
  const _Download({required this.output});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool busy = ref.watch(exportProvider).isLoading;
    final Plan plan = ref.watch(planProvider)!;
    return FButton(
      onPress: busy || !plan.valid ? null : () => ref.read(exportProvider.notifier).download(output),
      prefix: busy ? const FCircularProgress(size: .sm) : const Icon(FLucideIcons.download),
      child: ButtonLabel(switch (output) {
        .duplex => plan.zip ? t.booklet.zip : t.booklet.download,
        .fronts => '1 · ${t.booklet.front}',
        .backs => '2 · ${t.booklet.back}',
      }, scaleDown: true),
    );
  }
}
