import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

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
    'zh-Hant' => ['Convert TC', 'Convert SC', 'Convert JP'],
    'zh-Hans' => ['Convert SC', 'Convert TC', 'Convert JP'],
    _ => ['Convert JP', 'Convert SC', 'Convert TC'],
  };
  final FTypeface typeface = FTypeface.inherit(colors: colors, touch: true, fontFamilyFallback: fallback);
  return FThemeData(
    touch: true,
    colors: colors,
    typography: FTypography(display: typeface, body: typeface),
  );
}
