import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

final appPreferencesProvider =
    NotifierProvider<AppPreferencesNotifier, AppPreferences>(
      AppPreferencesNotifier.new,
    );

/// Manages non-secret theme, layout, digit style, sorting, animation,
/// auto-lock, and Hide Codes preferences backed by `SharedPreferences`.
final class AppPreferencesNotifier extends Notifier<AppPreferences> {
  static const _kThemeKey = 'sahayak_pref_theme';
  static const _kDynamicColorKey = 'sahayak_pref_dynamic_color';
  static const _kLegacyAutoLockKey = 'sahayak_pref_auto_lock';
  static const _kAutoLockNameKey = 'sahayak_pref_auto_lock_option';
  static const _kCardDensityKey = 'sahayak_pref_card_density';
  static const _kPrivacyMaskKey = 'sahayak_pref_privacy_mask';
  static const _kSearchBarPositionKey = 'sahayak_pref_search_bar_position';
  static const _kDigitStyleKey = 'sahayak_pref_digit_style';
  static const _kSortOrderKey = 'sahayak_pref_sort_order';
  static const _kAnimateCodeChangeKey = 'sahayak_pref_animate_code_change';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppPreferences build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final themeIndex = prefs.getInt(_kThemeKey);
    final densityIndex = prefs.getInt(_kCardDensityKey);

    return AppPreferences(
      themePreference:
          themeIndex != null &&
              themeIndex >= 0 &&
              themeIndex < AppThemePreference.values.length
          ? AppThemePreference.values[themeIndex]
          : AppThemePreference.system,
      dynamicColorEnabled: prefs.getBool(_kDynamicColorKey) ?? true,
      autoLockOption: _readAutoLockOption(prefs),
      cardDensity:
          densityIndex != null &&
              densityIndex >= 0 &&
              densityIndex < CardDensity.values.length
          ? CardDensity.values[densityIndex]
          : CardDensity.comfortable,
      privacyMaskByDefault: prefs.getBool(_kPrivacyMaskKey) ?? false,
      searchBarPosition: _readEnumByName(
        prefs.getString(_kSearchBarPositionKey),
        SearchBarPosition.values,
        SearchBarPosition.top,
      ),
      digitStyle: _readEnumByName(
        prefs.getString(_kDigitStyleKey),
        OtpDigitStyle.values,
        OtpDigitStyle.grouped,
      ),
      sortOrder: _readEnumByName(
        prefs.getString(_kSortOrderKey),
        AccountSortOrder.values,
        AccountSortOrder.issuerAsc,
      ),
      animateCodeChange: prefs.getBool(_kAnimateCodeChangeKey) ?? true,
    );
  }

  static AutoLockOption _readAutoLockOption(SharedPreferences prefs) {
    final storedName = prefs.getString(_kAutoLockNameKey);
    if (storedName != null) {
      return _readEnumByName(
        storedName,
        AutoLockOption.values,
        AutoLockOption.immediate,
      );
    }
    // Preserve compatibility with pre-Pass-B integer indices (0=immediate, 1=1m, 2=5m).
    return switch (prefs.getInt(_kLegacyAutoLockKey)) {
      1 => AutoLockOption.oneMinute,
      2 => AutoLockOption.fiveMinutes,
      _ => AutoLockOption.immediate,
    };
  }

  static T _readEnumByName<T extends Enum>(
    String? name,
    List<T> values,
    T fallback,
  ) {
    if (name == null) return fallback;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return fallback;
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
    await _prefs.setString(_kAutoLockNameKey, value.name);
  }

  Future<void> setCardDensity(CardDensity value) async {
    state = state.copyWith(cardDensity: value);
    await _prefs.setInt(_kCardDensityKey, value.index);
  }

  Future<void> setPrivacyMaskByDefault({required bool enabled}) async {
    state = state.copyWith(privacyMaskByDefault: enabled);
    await _prefs.setBool(_kPrivacyMaskKey, enabled);
  }

  Future<void> setHideCodes({required bool enabled}) =>
      setPrivacyMaskByDefault(enabled: enabled);

  Future<void> setSearchBarPosition(SearchBarPosition value) async {
    state = state.copyWith(searchBarPosition: value);
    await _prefs.setString(_kSearchBarPositionKey, value.name);
  }

  Future<void> setDigitStyle(OtpDigitStyle value) async {
    state = state.copyWith(digitStyle: value);
    await _prefs.setString(_kDigitStyleKey, value.name);
  }

  Future<void> setSortOrder(AccountSortOrder value) async {
    state = state.copyWith(sortOrder: value);
    await _prefs.setString(_kSortOrderKey, value.name);
  }

  Future<void> setAnimateCodeChange({required bool enabled}) async {
    state = state.copyWith(animateCodeChange: enabled);
    await _prefs.setBool(_kAnimateCodeChangeKey, enabled);
  }
}
