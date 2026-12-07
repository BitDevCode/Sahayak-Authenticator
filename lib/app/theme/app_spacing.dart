/// Strict 4px spatial geometry scale and soft corner radius tokens.
abstract final class AppSpacing {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s48 = 48;
  static const double s64 = 64;

  static const double radiusSmall = 6;
  static const double radiusInput = 10;
  static const double radiusCard = 12;
  static const double radiusSheet = 24;
  static const double radiusPill = 9999;

  static const double minTouchTarget = 48;

  /// Responsive breakpoint boundaries for Android phones, foldables/tablets,
  /// and future Windows/Linux desktop targets.
  static const double compactMaxWidth = 600;
  static const double mediumMaxWidth = 840;
}
