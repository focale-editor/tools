import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Minimum width for two tool panes.
const double toolBreakpoint = 760;

/// Adapts the shared website palette to ForUI's component roles.
FThemeData appTheme({required Color Function(String) color, required String language}) {
  final FColors colors = FTheme.neutral.dark.desktop.colors.copyWith(
    background: color('canvas-raised'),
    foreground: color('text'),
    primary: color('accent-bright'),
    primaryForeground: color('accent-contrast'),
    secondary: color('panel-strong'),
    secondaryForeground: color('text'),
    muted: color('panel'),
    mutedForeground: color('text-muted'),
    card: color('panel'),
    border: color('neutral-border'),
  );
  final List<String> fallback = switch (language) {
    'zh-Hant' => ['packages/focale_tools/Tools TC', 'packages/focale_tools/Tools SC', 'packages/focale_tools/Tools JP'],
    'zh-Hans' => ['packages/focale_tools/Tools SC', 'packages/focale_tools/Tools TC', 'packages/focale_tools/Tools JP'],
    _ => ['packages/focale_tools/Tools JP', 'packages/focale_tools/Tools SC', 'packages/focale_tools/Tools TC'],
  };
  final FTypeface typeface = FTypeface.inherit(colors: colors, touch: true, fontFamilyFallback: fallback);
  return FThemeData(
    touch: true,
    colors: colors,
    typography: FTypography(display: typeface, body: typeface),
  );
}

/// Shared workspace with a scrollable tool-specific pane on small screens.
class ToolWorkspace extends StatelessWidget {
  /// Main view on wide screens and first view on compact screens.
  final Widget preview;

  /// Optional settings pane, omitted during file loading and errors.
  final Widget? settings;

  /// Width of the settings pane when the columns are side by side.
  final double panelWidth;

  /// Space reserved for the settings when they appear below the preview.
  final double panelHeight;

  /// Optional compact preview constraint for documents with variable heights.
  final double Function(BoxConstraints)? previewHeight;

  /// Allows a short content-driven preview such as a list of document pages.
  final bool shrinkPreview;

  /// Creates the common responsive tool layout.
  const ToolWorkspace({
    super.key,
    required this.preview,
    this.settings,
    this.panelWidth = 384,
    this.panelHeight = 408,
    this.previewHeight,
    this.shrinkPreview = false,
  });

  @override
  Widget build(BuildContext context) {
    final FThemeData theme = context.theme;
    return ColoredBox(
      color: theme.colors.background,
      child: DefaultTextStyle(
        style: theme.typography.body.sm.copyWith(color: theme.colors.foreground),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final Widget? panel = settings;
            if (panel == null) return preview;
            if (bounds.maxWidth >= toolBreakpoint) {
              return Row(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(child: preview),
                  SizedBox(width: panelWidth, child: panel),
                ],
              );
            }
            final double? height = previewHeight?.call(bounds);
            return Column(
              crossAxisAlignment: .stretch,
              children: [
                if (height == null) ...[
                  Expanded(child: preview),
                  SizedBox(height: panelHeight.clamp(0, bounds.maxHeight), child: panel),
                ] else ...[
                  if (shrinkPreview)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: height),
                      child: preview,
                    )
                  else
                    SizedBox(height: height, child: preview),
                  Expanded(child: panel),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Shared actions for adding files and clearing the current queue.
class FileToolbar extends StatelessWidget {
  /// Label or current filename to fit in the remaining space.
  final String title;

  /// Localized file picker label.
  final String addLabel;

  /// Localized clear button label.
  final String clearLabel;

  /// Opens the local file picker.
  final VoidCallback? onAdd;

  /// Closes the current selection.
  final VoidCallback? onClear;

  /// Creates a toolbar that falls back to icons on narrow screens.
  const FileToolbar({
    super.key,
    required this.title,
    required this.addLabel,
    required this.clearLabel,
    required this.onAdd,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: .ellipsis,
            style: context.theme.typography.body.md.copyWith(fontWeight: .w600),
          ),
        ),
        if (bounds.maxWidth < 310)
          FButton.icon(
            semanticsLabel: addLabel,
            variant: .outline,
            onPress: onAdd,
            child: const Icon(FLucideIcons.plus),
          )
        else
          FButton(
            variant: .outline,
            mainAxisSize: .min,
            size: .sm,
            onPress: onAdd,
            prefix: const Icon(FLucideIcons.plus),
            child: Text(addLabel),
          ),
        const SizedBox(width: 6),
        FButton.icon(
          semanticsLabel: clearLabel,
          variant: .ghost,
          onPress: onClear,
          child: const Icon(FLucideIcons.trash2),
        ),
      ],
    ),
  );
}

/// Displays the exact integer used by an encoder or a tracing algorithm.
class ValueSlider extends StatelessWidget {
  /// Caption of the adjustable property.
  final String label;

  /// Current positive value.
  final int value;

  /// Inclusive upper limit.
  final int maximum;

  /// Optional unit after the value.
  final String unit;

  /// Reports a new setting or disables the slider if absent.
  final ValueChanged<int>? onChanged;

  /// Creates a controlled slider.
  const ValueSlider({
    super.key,
    required this.label,
    required this.value,
    this.maximum = 100,
    this.unit = ' %',
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text('$value$unit'),
        ],
      ),
      const SizedBox(height: 8),
      FSlider(
        enabled: onChanged != null,
        control: .liftedContinuous(
          value: FSliderValue(max: value / maximum),
          onChange: (v) => onChanged?.call((v.max * maximum).round().clamp(1, maximum)),
        ),
        tooltipBuilder: (control, v) => Text('${(v * maximum).round().clamp(1, maximum)}'),
      ),
    ],
  );
}

/// Settings pane with adjustable controls above its fixed actions.
class ToolPanel extends StatelessWidget {
  /// Controls filling the available height, usually in a scroll view.
  final Widget controls;

  /// Notices and buttons that stay visible while the controls scroll.
  final List<Widget> actions;

  /// Creates the tinted pane shared by all tools.
  const ToolPanel({super.key, required this.controls, required this.actions});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.theme.colors.muted,
    child: Padding(
      padding: const .all(18),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Expanded(child: controls),
          ...actions,
        ],
      ),
    ),
  );
}
