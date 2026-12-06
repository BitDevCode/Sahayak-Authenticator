import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

final appPreferencesProvider =
    NotifierProvider<AppPreferencesNotifier, AppPreferences>(
      AppPreferencesNotifier.new,
    );

/// Manages non-secret theme, density, auto-lock, and privacy-mask preferences.
final class AppPreferencesNotifier extends Notifier<AppPreferences> {
  static const _kThemeKey = 'sahayak_pref_theme';
  static const _kDynamicColorKey = 'sahayak_pref_dynamic_color';
  static const _kAutoLockKey = 'sahayak_pref_auto_lock';
  static const _kCardDensityKey = 'sahayak_pref_card_density';
  static const _kPrivacyMaskKey = 'sahayak_pref_privacy_mask';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppPreferences build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final themeIndex = prefs.getInt(_kThemeKey);
    final autoLockIndex = prefs.getInt(_kAutoLockKey);
    final densityIndex = prefs.getInt(_kCardDensityKey);

    return AppPreferences(
      themePreference:
          themeIndex != null &&
              themeIndex >= 0 &&
              themeIndex < AppThemePreference.values.length
          ? AppThemePreference.values[themeIndex]
          : AppThemePreference.system,
      dynamicColorEnabled: prefs.getBool(_kDynamicColorKey) ?? true,
      autoLockOption:
          autoLockIndex != null &&
              autoLockIndex >= 0 &&
              autoLockIndex < AutoLockOption.values.length
          ? AutoLockOption.values[autoLockIndex]
          : AutoLockOption.immediate,
      cardDensity:
          densityIndex != null &&
              densityIndex >= 0 &&
              densityIndex < CardDensity.values.length
          ? CardDensity.values[densityIndex]
          : CardDensity.comfortable,
      privacyMaskByDefault: prefs.getBool(_kPrivacyMaskKey) ?? false,
    );
  }

  Future<void> setThemePreference(AppThemePreference value) async {
    state = state.copyWith(themePreference: value);
    await _prefs.setInt(_kThemeKey, value.index);
  }

  Future<void> setDynamicColorEnabled({required bool enabled}) async {
    state = state.copyWith(dynamicColorEnabled: enabled);
    await _prefs.setBool(_kDynamicColorKey, enabled);
  }

  Future<void> setAutoLockOption(AutoLockOption value) async {
    state = state.copyWith(autoLockOption: value);
    await _prefs.setInt(_kAutoLockKey, value.index);
  }

  Future<void> setCardDensity(CardDensity value) async {
    state = state.copyWith(cardDensity: value);
    await _prefs.setInt(_kCardDensityKey, value.index);
  }

  Future<void> setPrivacyMaskByDefault({required bool enabled}) async {
    state = state.copyWith(privacyMaskByDefault: enabled);
    await _prefs.setBool(_kPrivacyMaskKey, enabled);
  }
}
