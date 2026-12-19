// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sahayak/app/theme/app_spacing.dart';

/// Centralized Material 3 theme builder for Sahayak.
///
/// Enforces:
/// - 60-30-10 color hierarchy (dominant base surface, structural cards/chrome,
///   focused slate-indigo accent for primary CTAs and active states).
/// - System Light, System Dark, AMOLED True-Black, and Material You Dynamic Color.
/// - Clear typographic weight hierarchy (400 body, 500 metadata/nav, 600 titles/CTAs,
///   700 headings/OTP codes) + tabular monospace figures (`tnum`) for OTP digits.
/// - Minimum 48x48dp interactive touch targets across controls.
abstract final class AppTheme {
  static const Color _seedColor = Color(0xFF3B5BDB);
  static const Color _amoledSurface = Color(0xFF000000);
  static const Color _amoledSurfaceContainer = Color(0xFF0E1116);
  static const Color _amoledSurfaceContainerHigh = Color(0xFF161B22);

  static ThemeData light({ColorScheme? dynamicScheme}) {
    final scheme = dynamicScheme ?? ColorScheme.fromSeed(seedColor: _seedColor);
    return _buildTheme(scheme);
  }

  static ThemeData dark({
    ColorScheme? dynamicScheme,
    bool amoledBlack = false,
  }) {
    final base =
        dynamicScheme ??
        ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        );
    final scheme = amoledBlack
        ? base.copyWith(
            surface: _amoledSurface,
            surfaceContainerLowest: _amoledSurface,
            surfaceContainerLow: _amoledSurfaceContainer,
            surfaceContainer: _amoledSurfaceContainer,
            surfaceContainerHigh: _amoledSurfaceContainerHigh,
            surfaceContainerHighest: _amoledSurfaceContainerHigh,
          )
        : base;
    return _buildTheme(scheme, amoledBlack: amoledBlack);
  }

  /// Transparent edge-to-edge system bar styling tuned for [brightness].
  static SystemUiOverlayStyle systemUiOverlayStyleFor(Brightness brightness) {
    final iconBrightness = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: iconBrightness,
      statusBarBrightness: brightness,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: iconBrightness,
      systemNavigationBarContrastEnforced: false,
    );
  }

  /// Monospace tabular-figure text style for OTP verification codes.
  ///
  /// Uses platform `monospace` with `FontFeature.tabularFigures()` so digits
  /// never jitter during 30s ticks and `flutter test` never depends on missing
  /// external binary font assets.
  static TextStyle otpCodeStyle(
    BuildContext context, {
    required bool expiringSoon,
    bool compact = false,
    bool isMasked = false,
  }) {
    final theme = Theme.of(context);
    final base = compact
        ? theme.textTheme.headlineSmall
        : theme.textTheme.headlineMedium;
    final color = isMasked
        ? theme.colorScheme.onSurfaceVariant
        : (expiringSoon
              ? theme.colorScheme.error
              : theme.colorScheme.onSurface);
    return (base ?? const TextStyle(fontSize: 28)).copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Roboto Mono', 'JetBrains Mono', 'monospace'],
      fontWeight: FontWeight.w600,
      letterSpacing: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );
  }

  static ThemeData _buildTheme(ColorScheme scheme, {bool amoledBlack = false}) {
    final baseText = scheme.brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    final textTheme = baseText.copyWith(
      headlineMedium: baseText.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
      ),
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleLarge: baseText.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: baseText.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: baseText.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: baseText.bodyLarge?.copyWith(fontWeight: FontWeight.w400),
      bodyMedium: baseText.bodyMedium?.copyWith(fontWeight: FontWeight.w400),
      labelLarge: baseText.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      labelMedium: baseText.labelMedium?.copyWith(fontWeight: FontWeight.w500),
      labelSmall: baseText.labelSmall?.copyWith(fontWeight: FontWeight.w500),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        systemOverlayStyle: systemUiOverlayStyleFor(scheme.brightness),
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          side: amoledBlack
              ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35))
              : BorderSide.none,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.25),
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.secondaryContainer,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.secondaryContainer,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        ),
      ),
    );
  }
}
