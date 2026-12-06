import 'package:flutter/foundation.dart';

enum AppThemePreference { system, light, dark, amoled }

enum AutoLockOption {
  immediate(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const AutoLockOption(this.inactivityDuration);

  final Duration inactivityDuration;
}

enum CardDensity { comfortable, compact }

/// Non-secret client UI preferences persisted in `SharedPreferences`.
@immutable
final class AppPreferences {
  const AppPreferences({
    this.themePreference = AppThemePreference.system,
    this.dynamicColorEnabled = true,
    this.autoLockOption = AutoLockOption.immediate,
    this.cardDensity = CardDensity.comfortable,
    this.privacyMaskByDefault = false,
  });

  final AppThemePreference themePreference;
  final bool dynamicColorEnabled;
  final AutoLockOption autoLockOption;
  final CardDensity cardDensity;
  final bool privacyMaskByDefault;

  AppPreferences copyWith({
    AppThemePreference? themePreference,
    bool? dynamicColorEnabled,
    AutoLockOption? autoLockOption,
    CardDensity? cardDensity,
    bool? privacyMaskByDefault,
  }) => AppPreferences(
    themePreference: themePreference ?? this.themePreference,
    dynamicColorEnabled: dynamicColorEnabled ?? this.dynamicColorEnabled,
    autoLockOption: autoLockOption ?? this.autoLockOption,
    cardDensity: cardDensity ?? this.cardDensity,
    privacyMaskByDefault: privacyMaskByDefault ?? this.privacyMaskByDefault,
  );
}
