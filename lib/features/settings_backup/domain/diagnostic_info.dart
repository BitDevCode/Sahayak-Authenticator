import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';

/// Semantic application version displayed in UI and bug-report diagnostics.
const String kSahayakAppVersion = '1.0.1';

/// Full application version string with build metadata for diagnostics.
const String sahayakAppVersion = '$kSahayakAppVersion+1';

/// Public open-source repository URL.
const String sahayakRepositoryUrl =
    'https://github.com/BitDevCode/Sahayak-Authenticator';

/// Public issue tracker URL for bug reports and feature requests.
const String sahayakIssuesUrl =
    'https://github.com/BitDevCode/Sahayak-Authenticator/issues';

/// Builds a strictly non-sensitive diagnostic summary for bug reports.
///
/// By construction, this helper accepts only app metadata, Android platform
/// diagnostics, and UI/lock preferences—never vault state, accounts, or keys.
String formatDiagnosticInfo({
  required DeviceDiagnostics diagnostics,
  required AppPreferences prefs,
  required bool biometricEnabled,
}) {
  final sdkLabel = diagnostics.androidSdkInt > 0
      ? 'API ${diagnostics.androidSdkInt}'
      : 'unknown';
  final abiLabel = diagnostics.primaryAbi.trim().isNotEmpty
      ? diagnostics.primaryAbi.trim()
      : 'unknown';

  return <String>[
    'Sahayak Authenticator Diagnostics',
    'App Version: $sahayakAppVersion',
    'Android SDK: $sdkLabel',
    'Primary ABI: $abiLabel',
    'Theme: ${prefs.themePreference.name} (dynamicColor=${prefs.dynamicColorEnabled})',
    'Auto-Lock: ${prefs.autoLockOption.name}',
    'Biometric Unlock: ${biometricEnabled ? 'enabled' : 'disabled'}',
    'Hide Codes: ${prefs.hideCodes}',
    'Search Bar Position: ${prefs.searchBarPosition.name}',
    'Digit Style: ${prefs.digitStyle.name}',
    'Sort Order: ${prefs.sortOrder.name}',
    'Card Density: ${prefs.cardDensity.name}',
    'Animate Code Change: ${prefs.animateCodeChange}',
  ].join('\n');
}
