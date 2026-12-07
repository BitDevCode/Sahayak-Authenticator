import 'package:flutter/foundation.dart';

enum AppThemePreference { system, light, dark, amoled }

enum SearchBarPosition { top, bottom }

enum OtpDigitStyle { grouped, continuous }

enum AccountSortOrder { issuerAsc, issuerDesc, accountAsc }

enum AutoLockOption {
  immediate(Duration.zero),
  thirtySeconds(Duration(seconds: 30)),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const AutoLockOption(this.inactivityDuration);

  final Duration inactivityDuration;
}

enum CardDensity { comfortable, compact }

/// Non-secret client UI & security preferences persisted locally in
/// `SharedPreferences`.
@immutable
final class AppPreferences {
  const AppPreferences({
    this.themePreference = AppThemePreference.system,
    this.dynamicColorEnabled = true,
    this.autoLockOption = AutoLockOption.immediate,
    this.cardDensity = CardDensity.comfortable,
    this.privacyMaskByDefault = false,
    this.searchBarPosition = SearchBarPosition.top,
    this.digitStyle = OtpDigitStyle.grouped,
    this.sortOrder = AccountSortOrder.issuerAsc,
    this.animateCodeChange = true,
  });

  final AppThemePreference themePreference;
  final bool dynamicColorEnabled;
  final AutoLockOption autoLockOption;
  final CardDensity cardDensity;
  final bool privacyMaskByDefault;
  final SearchBarPosition searchBarPosition;
  final OtpDigitStyle digitStyle;
  final AccountSortOrder sortOrder;
  final bool animateCodeChange;

  /// Convenience alias for tap-to-reveal privacy masking (`Hide Codes`).
  bool get hideCodes => privacyMaskByDefault;

  AppPreferences copyWith({
    AppThemePreference? themePreference,
    bool? dynamicColorEnabled,
    AutoLockOption? autoLockOption,
    CardDensity? cardDensity,
    bool? privacyMaskByDefault,
    SearchBarPosition? searchBarPosition,
    OtpDigitStyle? digitStyle,
    AccountSortOrder? sortOrder,
    bool? animateCodeChange,
  }) => AppPreferences(
    themePreference: themePreference ?? this.themePreference,
    dynamicColorEnabled: dynamicColorEnabled ?? this.dynamicColorEnabled,
    autoLockOption: autoLockOption ?? this.autoLockOption,
    cardDensity: cardDensity ?? this.cardDensity,
    privacyMaskByDefault: privacyMaskByDefault ?? this.privacyMaskByDefault,
    searchBarPosition: searchBarPosition ?? this.searchBarPosition,
    digitStyle: digitStyle ?? this.digitStyle,
    sortOrder: sortOrder ?? this.sortOrder,
    animateCodeChange: animateCodeChange ?? this.animateCodeChange,
  );
}
