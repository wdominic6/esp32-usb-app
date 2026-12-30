import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/app_platform_service.dart';

/// Semantic color tokens mirrored 1:1 from the Figma "Oscilloscope Precision Lab"
/// design system (`Color / Dark` and `Color / Light` collections).
@immutable
class LabColors extends ThemeExtension<LabColors> {
  const LabColors({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.consoleSurface,
    required this.navBar,
    required this.borderSubtle,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.ble,
    required this.bleTint,
    required this.usb,
    required this.usbTint,
    required this.warning,
    required this.warningTint,
    required this.error,
    required this.errorTint,
    required this.chartPalette,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color consoleSurface;
  final Color navBar;
  final Color borderSubtle;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;
  final Color ble;
  final Color bleTint;
  final Color usb;
  final Color usbTint;
  final Color warning;
  final Color warningTint;
  final Color error;
  final Color errorTint;
  final List<Color> chartPalette;

  static const LabColors dark = LabColors(
    canvas: Color(0xFF0B0F14),
    surface: Color(0xFF121821),
    surfaceElevated: Color(0xFF1A222E),
    consoleSurface: Color(0xFF070A0E),
    navBar: Color(0xFF0E141C),
    borderSubtle: Color(0xFF222D3D),
    borderStrong: Color(0xFF334155),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    accent: Color(0xFF22D3EE),
    onAccent: Color(0xFF042029),
    accentContainer: Color(0xFF0D3542),
    onAccentContainer: Color(0xFFA5F3FC),
    ble: Color(0xFF60A5FA),
    bleTint: Color(0xFF172B4D),
    usb: Color(0xFF34D399),
    usbTint: Color(0xFF0D3326),
    warning: Color(0xFFFBBF24),
    warningTint: Color(0xFF3B2908),
    error: Color(0xFFF87171),
    errorTint: Color(0xFF3D1519),
    chartPalette: [
      Color(0xFF22D3EE),
      Color(0xFF34D399),
      Color(0xFFFBBF24),
      Color(0xFFA78BFA),
      Color(0xFFFB7185),
    ],
  );

  static const LabColors light = LabColors(
    canvas: Color(0xFFF4F7FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEBF0F6),
    consoleSurface: Color(0xFFF8FAFC),
    navBar: Color(0xFFFFFFFF),
    borderSubtle: Color(0xFFDCE4EE),
    borderStrong: Color(0xFFCBD5E1),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    accent: Color(0xFF0E7490),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFCFFAFE),
    onAccentContainer: Color(0xFF083344),
    ble: Color(0xFF2563EB),
    bleTint: Color(0xFFDBEAFE),
    usb: Color(0xFF059669),
    usbTint: Color(0xFFD1FAE5),
    warning: Color(0xFFD97706),
    warningTint: Color(0xFFFEF3C7),
    error: Color(0xFFDC2626),
    errorTint: Color(0xFFFEE2E2),
    chartPalette: [
      Color(0xFF0891B2),
      Color(0xFF059669),
      Color(0xFFD97706),
      Color(0xFF7C3AED),
      Color(0xFFE11D48),
    ],
  );

  @override
  LabColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? consoleSurface,
    Color? navBar,
    Color? borderSubtle,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? onAccent,
    Color? accentContainer,
    Color? onAccentContainer,
    Color? ble,
    Color? bleTint,
    Color? usb,
    Color? usbTint,
    Color? warning,
    Color? warningTint,
    Color? error,
    Color? errorTint,
    List<Color>? chartPalette,
  }) {
    return LabColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      consoleSurface: consoleSurface ?? this.consoleSurface,
      navBar: navBar ?? this.navBar,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentContainer: accentContainer ?? this.accentContainer,
      onAccentContainer: onAccentContainer ?? this.onAccentContainer,
      ble: ble ?? this.ble,
      bleTint: bleTint ?? this.bleTint,
      usb: usb ?? this.usb,
      usbTint: usbTint ?? this.usbTint,
      warning: warning ?? this.warning,
      warningTint: warningTint ?? this.warningTint,
      error: error ?? this.error,
      errorTint: errorTint ?? this.errorTint,
      chartPalette: chartPalette ?? this.chartPalette,
    );
  }

  @override
  LabColors lerp(covariant ThemeExtension<LabColors>? other, double t) {
    if (other is! LabColors) return this;
    return LabColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      consoleSurface: Color.lerp(consoleSurface, other.consoleSurface, t)!,
      navBar: Color.lerp(navBar, other.navBar, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentContainer: Color.lerp(accentContainer, other.accentContainer, t)!,
      onAccentContainer:
          Color.lerp(onAccentContainer, other.onAccentContainer, t)!,
      ble: Color.lerp(ble, other.ble, t)!,
      bleTint: Color.lerp(bleTint, other.bleTint, t)!,
      usb: Color.lerp(usb, other.usb, t)!,
      usbTint: Color.lerp(usbTint, other.usbTint, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningTint: Color.lerp(warningTint, other.warningTint, t)!,
      error: Color.lerp(error, other.error, t)!,
      errorTint: Color.lerp(errorTint, other.errorTint, t)!,
      chartPalette: List<Color>.generate(
        chartPalette.length,
        (i) => Color.lerp(
          chartPalette[i],
          other.chartPalette[i % other.chartPalette.length],
          t,
        )!,
      ),
    );
  }
}

extension LabColorsContext on BuildContext {
  LabColors get lab {
    final ext = Theme.of(this).extension<LabColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? LabColors.dark
        : LabColors.light;
  }
}

/// Shared spacing and corner radius constants matching the Figma `Spacing & Radius` collection.
abstract final class LabMetrics {
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 20;
  static const double space2xl = 24;

  static const double radiusXs = 6;
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 20;
  static const double radiusFull = 999;
}

/// Builds the Dark and Light Material 3 themes from the Hardware Lab design tokens.
abstract final class LabTheme {
  static ThemeData light() => _build(Brightness.light, LabColors.light);
  static ThemeData dark() => _build(Brightness.dark, LabColors.dark);

  static ThemeData _build(Brightness brightness, LabColors c) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentContainer,
      onPrimaryContainer: c.onAccentContainer,
      secondary: c.ble,
      onSecondary: isDark ? const Color(0xFF0A192F) : Colors.white,
      secondaryContainer: c.bleTint,
      onSecondaryContainer: c.ble,
      tertiary: c.warning,
      onTertiary: isDark ? const Color(0xFF1F1602) : Colors.white,
      tertiaryContainer: c.warningTint,
      onTertiaryContainer: c.warning,
      error: c.error,
      onError: isDark ? const Color(0xFF2B0A0E) : Colors.white,
      errorContainer: c.errorTint,
      onErrorContainer: c.error,
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderStrong,
      outlineVariant: c.borderSubtle,
      surfaceContainerLowest: c.consoleSurface,
      surfaceContainerLow: c.canvas,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surfaceElevated,
      surfaceContainerHighest: c.surfaceElevated,
    );

    final baseText =
        (isDark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(
              bodyColor: c.textPrimary,
              displayColor: c.textPrimary,
            );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.canvas,
      textTheme: baseText.copyWith(
        titleLarge: baseText.titleLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: c.textPrimary,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: c.textPrimary,
        ),
        titleSmall: baseText.titleSmall?.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
        bodyMedium: baseText.bodyMedium?.copyWith(
          fontSize: 13,
          color: c.textPrimary,
        ),
        bodySmall: baseText.bodySmall?.copyWith(
          fontSize: 11.5,
          color: c.textSecondary,
          height: 1.4,
        ),
        labelMedium: baseText.labelMedium?.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: c.textSecondary,
        ),
        labelSmall: baseText.labelSmall?.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.7,
          color: c.textMuted,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.navBar,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 14,
        shape: Border(
          bottom: BorderSide(color: c.borderSubtle, width: 1),
        ),
        titleTextStyle: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: c.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusMd),
          side: BorderSide(color: c.borderSubtle, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: c.navBar,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: c.accentContainer,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 21,
            color: selected ? c.accent : c.textSecondary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            letterSpacing: selected ? 0.2 : 0,
            color: selected ? c.accent : c.textSecondary,
          );
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
            ),
          ),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return BorderSide(color: c.accent, width: 1);
            }
            return BorderSide(color: c.borderSubtle, width: 1);
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return c.accentContainer;
            }
            return c.surfaceElevated;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return c.textMuted;
            }
            if (states.contains(WidgetState.selected)) {
              return c.onAccentContainer;
            }
            return c.textSecondary;
          }),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceElevated,
        selectedColor: c.accentContainer,
        secondarySelectedColor: c.accentContainer,
        disabledColor: c.surfaceElevated.withValues(alpha: 0.5),
        side: BorderSide(color: c.borderSubtle, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusFull),
        ),
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: c.textSecondary,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: c.onAccentContainer,
        ),
        checkmarkColor: c.accent,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          side: BorderSide(color: c.borderStrong, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceElevated,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        hintStyle: TextStyle(color: c.textMuted, fontSize: 12.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          borderSide: BorderSide(color: c.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          borderSide: BorderSide(color: c.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
          borderSide: BorderSide(color: c.borderSubtle.withValues(alpha: 0.6)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.textMuted.withValues(alpha: 0.6);
          }
          if (states.contains(WidgetState.selected)) {
            return isDark ? c.canvas : Colors.white;
          }
          return c.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.surfaceElevated.withValues(alpha: 0.5);
          }
          if (states.contains(WidgetState.selected)) {
            return c.accent;
          }
          return c.surfaceElevated;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return c.borderStrong;
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: c.borderStrong,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(LabMetrics.radiusLg),
          ),
          side: BorderSide(color: c.borderSubtle, width: 1),
        ),
      ),
      extensions: [c],
    );
  }
}

/// Manages Light / Dark / System theme mode across the entire app.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.read(initialPreferencesProvider).themeModeName;
    return switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  void setMode(ThemeMode mode) {
    state = mode;
    unawaited(
      ref.read(appPlatformServiceProvider).setThemeModeName(mode.name),
    );
  }

  void toggleFrom(Brightness activeBrightness) {
    setMode(
      activeBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);
