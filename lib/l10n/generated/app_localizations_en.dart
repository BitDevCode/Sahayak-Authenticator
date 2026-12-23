// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Sahayak';

  @override
  String get navVault => 'Vault';

  @override
  String get navSettings => 'Settings';

  @override
  String get actionAddAccount => 'Add account';

  @override
  String get actionLockVault => 'Lock vault';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get actionSave => 'Save';

  @override
  String get actionContinue => 'Continue';

  @override
  String get actionClose => 'Close';

  @override
  String get actionBack => 'Back';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionPin => 'Pin to top';

  @override
  String get actionUnpin => 'Unpin';

  @override
  String get actionCopyCode => 'Copy code';

  @override
  String get actionNextHotpCode => 'Generate next code';

  @override
  String get actionRevealCode => 'Reveal code';

  @override
  String get actionHideCode => 'Hide code';

  @override
  String get actionUsePassword => 'Use master password';

  @override
  String get setupTitle => 'Create your offline vault';

  @override
  String get setupSubtitle =>
      'Your 2FA codes stay encrypted on this device with XChaCha20-Poly1305 and Argon2id. No internet permission, no cloud accounts.';

  @override
  String get setupMasterPasswordLabel => 'Master password';

  @override
  String get setupConfirmPasswordLabel => 'Confirm master password';

  @override
  String get setupPasswordHelper =>
      'Use at least 12 characters. A passphrase of 4+ words is strongly recommended.';

  @override
  String get setupCreateVaultButton => 'Create encrypted vault';

  @override
  String get setupRestoreBackupButton => 'Restore from .sahayak backup';

  @override
  String get setupPasswordMismatch => 'Passwords do not match.';

  @override
  String setupPasswordTooShort(int minLength) {
    return 'Master password must be at least $minLength characters.';
  }

  @override
  String get setupStrengthWeak => 'Weak';

  @override
  String get setupStrengthFair => 'Fair';

  @override
  String get setupStrengthGood => 'Good';

  @override
  String get setupStrengthStrong => 'Strong';

  @override
  String setupStrengthLabel(String strength) {
    return 'Password strength: $strength';
  }

  @override
  String get setupShowPasswordTooltip => 'Toggle password visibility';

  @override
  String get lockTitle => 'Vault locked';

  @override
  String get lockSubtitle =>
      'Enter your master password or use biometrics to decrypt your codes.';

  @override
  String get lockPasswordLabel => 'Master password';

  @override
  String get lockUnlockButton => 'Unlock vault';

  @override
  String get lockUnlockingButton => 'Unlocking vault…';

  @override
  String get lockBiometricButton => 'Unlock with biometrics';

  @override
  String get lockBiometricPromptTitle => 'Unlock Sahayak';

  @override
  String get lockBiometricPromptSubtitle =>
      'Verify your identity to unlock your 2FA vault';

  @override
  String get lockKeyInvalidatedBanner =>
      'Device biometrics changed. Unlock once with your master password, then re-enable biometric unlock in Settings.';

  @override
  String get lockoutBannerTitle => 'Unlock temporarily paused';

  @override
  String lockoutBannerMessage(String formattedTime) {
    return 'Too many failed attempts. Try again in $formattedTime.';
  }

  @override
  String lockFailedAttemptsHint(int count) {
    return 'Incorrect master password ($count failed attempts).';
  }

  @override
  String get lockOfflineTrustFooter => 'Offline vault · Zero network';

  @override
  String get homeSearchHint => 'Search issuer, account, or tag';

  @override
  String get homeClearSearchTooltip => 'Clear search';

  @override
  String get homeAllTagsChip => 'All';

  @override
  String get homeEmptyTitle => 'No accounts yet';

  @override
  String get homeEmptySubtitle =>
      'Tap Add account to scan a QR code, import a QR image, or enter a Base32 key.';

  @override
  String get homeNoSearchResultsTitle => 'No matching accounts';

  @override
  String get homeNoSearchResultsSubtitle =>
      'Try a different search term or clear your active tag filter.';

  @override
  String get homeCodeCopiedSnackbar =>
      'Code copied. Clipboard auto-clears in 30 seconds.';

  @override
  String get homeCodeCopiedPill => 'Copied';

  @override
  String get homePrivacyModeEnableTooltip => 'Hide verification codes';

  @override
  String get homePrivacyModeDisableTooltip => 'Show verification codes';

  @override
  String get homePrivacyMaskedCode => '••• •••';

  @override
  String homeHotpLabel(int counter) {
    return 'HOTP · Counter $counter';
  }

  @override
  String homeCountdownSemantic(int seconds) {
    return '$seconds seconds remaining';
  }

  @override
  String homeAccountCardSemantic(String issuer, String accountName) {
    return '$issuer, $accountName. Tap to copy verification code, long press for options.';
  }

  @override
  String homeAccountHeaderSemantic(String issuer, String accountName) {
    return '$issuer, account $accountName';
  }

  @override
  String homeCopyCodeSemantic(String issuer, String accountName) {
    return 'Copy verification code for $issuer, $accountName';
  }

  @override
  String homeRevealCodeSemantic(String issuer, String accountName) {
    return 'Reveal hidden verification code for $issuer, $accountName';
  }

  @override
  String get homeCodeHiddenSemantic =>
      'Verification code hidden. Tap to reveal.';

  @override
  String homeDeleteConfirmTitle(String issuer) {
    return 'Delete $issuer?';
  }

  @override
  String homeDeleteConfirmMessage(String accountName) {
    return 'This removes $accountName from your vault. Make sure you have disabled 2FA on the service or saved an encrypted backup first.';
  }

  @override
  String get homeAccountDeletedSnackbar => 'Account removed from vault.';

  @override
  String get homeHotpAdvancedSnackbar => 'Generated next HOTP code.';

  @override
  String get editorTitleAdd => 'Add account';

  @override
  String get editorTitleEdit => 'Edit account';

  @override
  String get editorTabScanQr => 'Scan QR';

  @override
  String get editorTabImportImage => 'QR image';

  @override
  String get editorTabManual => 'Manual';

  @override
  String get scannerTitle => 'Scan QR code';

  @override
  String get scannerTorchTooltip => 'Toggle flashlight';

  @override
  String get scannerActionQrImage => 'QR image';

  @override
  String get scannerActionEnterManually => 'Enter manually';

  @override
  String get scannerCameraDeniedTitle => 'Camera access is off';

  @override
  String get scannerCameraUnavailableTitle => 'Camera unavailable';

  @override
  String get scannerCameraOptionalMessage =>
      'Camera access is optional. You can import a QR image from Photos or enter your Base32 secret key manually below.';

  @override
  String get scannerGrantCameraButton => 'Allow camera access';

  @override
  String get editorCameraHint => 'Align QR code in frame · Offline only.';

  @override
  String get editorImportImageButton => 'Choose QR image from Photos';

  @override
  String get editorImportImageHint =>
      'Uses Android System Photo Picker. Zero storage permissions required.';

  @override
  String get editorImportImageNoQrFound =>
      'No valid 2FA QR code was found in the selected image.';

  @override
  String get editorIssuerLabel => 'Issuer';

  @override
  String get editorIssuerHint => 'e.g. GitHub, Proton, Fastmail';

  @override
  String get editorAccountNameLabel => 'Account name';

  @override
  String get editorAccountNameHint => 'e.g. you@example.org';

  @override
  String get editorSecretLabel => 'Secret key (Base32)';

  @override
  String get editorSecretHint => 'JBSW Y3DP EHPK 3PXP';

  @override
  String get editorSecretValidHelper => 'Valid Base32 secret';

  @override
  String get editorSecretInvalidHelper =>
      'Enter a valid RFC 4648 Base32 secret (A–Z, 2–7)';

  @override
  String get editorPasteSecretTooltip => 'Paste secret key';

  @override
  String get editorTagsLabel => 'Tags (comma-separated)';

  @override
  String get editorTagsHint => 'Work, Finance, Recovery';

  @override
  String get editorAdvancedToggle => 'Advanced OTP parameters';

  @override
  String get editorOtpTypeLabel => 'Type';

  @override
  String get editorOtpTypeTotp => 'Time-based (TOTP)';

  @override
  String get editorOtpTypeHotp => 'Counter-based (HOTP)';

  @override
  String get editorAlgorithmLabel => 'Hash algorithm';

  @override
  String get editorDigitsLabel => 'Digits';

  @override
  String get editorPeriodLabel => 'Period (seconds)';

  @override
  String get editorCounterLabel => 'Initial counter';

  @override
  String get editorSaveAccountButton => 'Save account';

  @override
  String get editorUpdateAccountButton => 'Update details';

  @override
  String get editorRequiredFieldError => 'This field is required.';

  @override
  String get editorInvalidNumberError => 'Enter a valid positive number.';

  @override
  String get editorSecretClearedOnFailureNote =>
      'For your security, the secret key was cleared. Re-enter it to try saving again.';

  @override
  String get editorAccountAddedSnackbar => 'Account added to vault.';

  @override
  String get editorAccountUpdatedSnackbar => 'Account details updated.';

  @override
  String get editorScannedPreviewTitle => 'Confirm scanned account';

  @override
  String editorScannedPreviewSubtitle(
    String otpType,
    String algorithm,
    int digits,
  ) {
    return '$otpType · $algorithm · $digits digits';
  }

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionSecurity => 'Security';

  @override
  String get settingsSectionBackup => 'Encrypted Backup (.sahayak)';

  @override
  String get settingsSectionManageData => 'Manage Your Data';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsSectionSupport => 'Support';

  @override
  String get settingsSectionShare => 'Share';

  @override
  String get settingsSectionAbout => 'Privacy & Audit';

  @override
  String get settingsBiometricTitle => 'Biometric unlock';

  @override
  String get settingsBiometricSubtitle =>
      'Unlock with device biometrics via Android Keystore.';

  @override
  String get settingsBiometricUnavailable =>
      'Strong biometrics are not available or enrolled on this device.';

  @override
  String get settingsBiometricPromptEnableTitle => 'Enable biometric unlock';

  @override
  String get settingsBiometricPromptEnableSubtitle =>
      'Confirm your biometrics to bind this vault to hardware keystore';

  @override
  String get settingsBiometricEnabledSnackbar => 'Biometric unlock enabled.';

  @override
  String get settingsBiometricDisabledSnackbar =>
      'Biometric unlock disabled and vault re-sealed.';

  @override
  String get settingsAutoLockTitle => 'Auto-lock timeout';

  @override
  String get settingsAutoLockSubtitle =>
      'Lock vault automatically after inactivity.';

  @override
  String get settingsAutoLockImmediate => 'Immediate';

  @override
  String get settingsAutoLock30Sec => '30 seconds';

  @override
  String get settingsAutoLock1Min => '1 minute';

  @override
  String get settingsAutoLock5Min => '5 minutes';

  @override
  String get settingsHideCodesTitle => 'Hide codes';

  @override
  String get settingsHideCodesSubtitle =>
      'Mask digits until tapped; auto-hides after 5 seconds.';

  @override
  String get settingsLocalBackupsSyncTitle => 'Local backups & offline sync';

  @override
  String get settingsLocalBackupsSyncSubtitle =>
      'Store encrypted .sahayak files in any synced folder.';

  @override
  String get settingsChangePasswordTitle => 'Change master password';

  @override
  String get settingsChangePasswordSubtitle =>
      'Re-encrypt your vault with a new master password.';

  @override
  String get settingsCurrentPasswordLabel => 'Current master password';

  @override
  String get settingsNewPasswordLabel => 'New master password';

  @override
  String get settingsConfirmNewPasswordLabel => 'Confirm new master password';

  @override
  String get settingsPasswordChangedSnackbar => 'Master password updated.';

  @override
  String get settingsExportBackupTitle => 'Export encrypted backup';

  @override
  String get settingsExportBackupSubtitle =>
      'Save a portable encrypted .sahayak backup file.';

  @override
  String get settingsExportConfirmTitle => 'Confirm master password';

  @override
  String get settingsExportConfirmBody =>
      'Enter your master password to seal a portable encrypted .sahayak backup.';

  @override
  String get settingsExportSuccessSnackbar =>
      'Encrypted backup saved successfully.';

  @override
  String get settingsImportBackupTitle => 'Import / restore backup';

  @override
  String get settingsImportBackupSubtitle =>
      'Inspect a .sahayak backup and Merge or Replace.';

  @override
  String get settingsImportPasswordTitle => 'Decrypt backup file';

  @override
  String get settingsImportPasswordLabel => 'Backup master password';

  @override
  String get settingsRestoreModeTitle => 'Choose restore strategy';

  @override
  String settingsRestoreSummary(
    int incomingTotal,
    int newAccounts,
    int conflictCount,
  ) {
    return 'Found $incomingTotal accounts ($newAccounts new, $conflictCount conflicts).';
  }

  @override
  String get settingsRestoreModeMerge => 'Merge into current vault';

  @override
  String get settingsRestoreModeMergeDesc =>
      'Adds new accounts and lets you resolve any conflicts per account.';

  @override
  String get settingsRestoreModeReplace => 'Replace current vault';

  @override
  String get settingsRestoreModeReplaceDesc =>
      'Overwrites all local accounts with the backup. Requires explicit confirmation.';

  @override
  String get settingsRestoreReplaceWarning =>
      'This will permanently overwrite your current local vault and remove its local biometric binding.';

  @override
  String get settingsRestoreReplaceConfirmCheck =>
      'I understand my current local vault will be replaced.';

  @override
  String get settingsConflictTitle => 'Resolve account conflicts';

  @override
  String get settingsConflictKeepLocal => 'Keep local';

  @override
  String get settingsConflictUseIncoming => 'Use backup';

  @override
  String get settingsConflictKeepBoth => 'Keep both';

  @override
  String settingsRestoreSuccessSnackbar(int count) {
    return 'Backup restored ($count accounts active).';
  }

  @override
  String get settingsThemeTitle => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeAmoled => 'AMOLED Black';

  @override
  String get settingsDynamicColorTitle => 'Material You dynamic color';

  @override
  String get settingsDynamicColorSubtitle =>
      'Adapt accents from device wallpaper on Android 12+.';

  @override
  String get settingsSearchPositionTitle => 'Search bar position';

  @override
  String get settingsSearchPositionTop => 'Top';

  @override
  String get settingsSearchPositionBottom => 'Bottom';

  @override
  String get settingsDigitStyleTitle => 'Digit style';

  @override
  String get settingsDigitStyleGrouped => 'Grouped (123 456)';

  @override
  String get settingsDigitStyleContinuous => 'Continuous (123456)';

  @override
  String get settingsSortOrderTitle => 'Sorting';

  @override
  String get settingsSortOrderSubtitle => 'Order accounts in your vault list.';

  @override
  String get settingsSortIssuerAsc => 'Issuer (A–Z)';

  @override
  String get settingsSortIssuerDesc => 'Issuer (Z–A)';

  @override
  String get settingsSortAccountAsc => 'Account (A–Z)';

  @override
  String get settingsAnimateCodeTitle => 'Animate code change';

  @override
  String get settingsAnimateCodeSubtitle =>
      'Subtle transition when verification codes roll over to a new period.';

  @override
  String get settingsDensityTitle => 'Card density';

  @override
  String get settingsDensityComfortable => 'Comfortable';

  @override
  String get settingsDensityCompact => 'Compact';

  @override
  String get settingsPrivacyToggleTitle => 'Mask codes by default';

  @override
  String get settingsPrivacyToggleSubtitle =>
      'Require tapping an account card to reveal its digits.';

  @override
  String get settingsHowToUseTitle => 'How to use';

  @override
  String get settingsHowToUseSubtitle =>
      'Offline guide to QR scanning, biometrics, backups, and device transfers.';

  @override
  String get settingsFeedbackTitle => 'Feedback & bug reports';

  @override
  String get settingsFeedbackSubtitle =>
      'Open GitHub Issues in your browser to report bugs or request features.';

  @override
  String get settingsCopyDiagnosticsTitle => 'Copy diagnostic info';

  @override
  String get settingsCopyDiagnosticsSubtitle =>
      'Copy non-sensitive app and device configuration for bug reports. Never includes vault data or secrets.';

  @override
  String get settingsDiagnosticsCopiedSnackbar =>
      'Diagnostic info copied (no vault data or secrets included).';

  @override
  String get settingsInviteFriendTitle => 'Invite a friend';

  @override
  String get settingsInviteFriendSubtitle =>
      'Share Sahayak\'s open-source repository via Android\'s share sheet.';

  @override
  String get settingsInviteFriendSubject =>
      'Sahayak — Offline Open-Source 2FA Authenticator';

  @override
  String get settingsInviteFriendMessage =>
      'Check out Sahayak, an offline-first, open-source 2FA authenticator for Android with a pure Rust cryptographic core and zero internet permission: https://github.com/BitDevCode/Sahayak-Authenticator';

  @override
  String get settingsRateStarTitle => 'Rate / star Sahayak';

  @override
  String get settingsRateStarSubtitle =>
      'Visit the open-source repository on GitHub.';

  @override
  String get settingsBrowserUnavailableSnackbar =>
      'Could not open link in browser.';

  @override
  String get settingsShareUnavailableSnackbar =>
      'Could not open Android share sheet.';

  @override
  String settingsAboutTitle(String version) {
    return 'Sahayak v$version (GPL-3.0)';
  }

  @override
  String get settingsAboutSubtitle =>
      'Zero INTERNET permission · Zero telemetry · Pure RustCrypto core';

  @override
  String get settingsAuditSheetTitle => 'Cryptography & Privacy Audit';

  @override
  String get settingsAuditSheetSubtitle =>
      'Offline security guarantees enforced by the pure Rust core.';

  @override
  String get settingsAuditKdfTitle => 'Argon2id key derivation';

  @override
  String get settingsAuditKdfBody =>
      'Master passwords derive a key-encryption key using Argon2id with a unique per-vault salt and automatic hardware-calibrated parameters.';

  @override
  String get settingsAuditAeadTitle => 'XChaCha20-Poly1305 AEAD';

  @override
  String get settingsAuditAeadBody =>
      'Every vault payload and .sahayak backup is authenticated and encrypted with a fresh random nonce using XChaCha20-Poly1305.';

  @override
  String get settingsAuditKeystoreTitle => 'Android Keystore biometrics';

  @override
  String get settingsAuditKeystoreBody =>
      'Biometric unlock wraps a hardware-backed AES-256-GCM key in StrongBox or TEE that automatically invalidates if new biometrics are enrolled.';

  @override
  String get settingsAuditOfflineTitle => 'Zero INTERNET permission';

  @override
  String get settingsAuditOfflineBody =>
      'Sahayak declares no network permissions, sends zero telemetry, and processes all QR decoding and TOTP/HOTP math strictly on-device.';

  @override
  String get settingsAuditLicenseTitle => 'Open-source GPL-3.0';

  @override
  String get settingsAuditLicenseBody =>
      'Source code and cryptographic primitives are auditable under the GNU General Public License v3.0.';

  @override
  String get howToUseTitle => 'How to Use Sahayak';

  @override
  String get howToUseAddAccountsTitle => '1. Adding accounts';

  @override
  String get howToUseAddAccountsBody =>
      'Tap Add account on Vault Home to open the full-screen offline QR scanner. You can toggle the flashlight, pick an existing QR screenshot via Android\'s zero-permission Photo Picker (QR image), or enter an RFC 4648 Base32 secret key manually.';

  @override
  String get howToUseCopyHideTitle => '2. Tap-to-copy & Hide codes';

  @override
  String get howToUseCopyHideBody =>
      'Tap any account card to copy its verification code. Copied codes are flagged as sensitive on Android 13+ and cleared automatically after 30 seconds. Enable Hide codes in Security (or via the eye icon) to mask digits until tapped; revealed codes hide automatically after 5 seconds and whenever the vault locks.';

  @override
  String get howToUseLockTitle => '3. Biometrics & auto-lock';

  @override
  String get howToUseLockBody =>
      'Enable Biometric unlock in Security to bind a hardware-backed Android Keystore key (StrongBox / TEE). Choose an Auto-lock timeout (Immediate, 30 seconds, 1 minute, or 5 minutes) to balance security and convenience. Manual Lock always locks and wipes vault memory immediately.';

  @override
  String get howToUseBackupTitle => '4. Encrypted backups & offline sync';

  @override
  String get howToUseBackupBody =>
      'Export an encrypted .sahayak backup via Manage Your Data. Your master password is required to seal the file, and device-local biometric keys are stripped automatically. To sync across devices without giving Sahayak internet access, save backups into a Syncthing or Nextcloud local folder via Android SAF.';

  @override
  String get howToUseTransferTitle => '5. Transferring to a new device';

  @override
  String get howToUseTransferBody =>
      'Copy your encrypted .sahayak file to the new device (USB, Syncthing, or local storage), install Sahayak, and choose Restore from .sahayak backup on first launch—or use Import / restore backup in Settings to Merge or Replace an existing vault.';

  @override
  String get errorVaultAlreadyExists =>
      'A vault already exists on this device.';

  @override
  String get errorVaultNotFound => 'No vault file was found.';

  @override
  String get errorVaultLocked =>
      'Unlock your vault first to perform this action.';

  @override
  String get errorAuthenticationFailed => 'Incorrect master password.';

  @override
  String errorLockedOut(int seconds) {
    return 'Vault is temporarily locked out for ${seconds}s.';
  }

  @override
  String get errorIntegrityCheckFailed =>
      'Vault integrity verification failed. The file may be corrupted or tampered with.';

  @override
  String errorUnsupportedVaultVersion(int version) {
    return 'This backup uses unsupported vault format version $version.';
  }

  @override
  String get errorUnsupportedCipher =>
      'This vault uses an unsupported encryption cipher.';

  @override
  String get errorMalformedEnvelope =>
      'The selected file is not a valid .sahayak vault.';

  @override
  String get errorBiometricUnavailable =>
      'Biometric unlock is unavailable for this vault.';

  @override
  String get errorInvalidOtpUri => 'Invalid otpauth:// QR code.';

  @override
  String get errorInvalidBase32Secret => 'Invalid Base32 secret key.';

  @override
  String get errorInvalidAccountParameters =>
      'Please check the account parameters and try again.';

  @override
  String get errorAccountNotFound => 'That account could not be found.';

  @override
  String errorWeakPassword(int minLength) {
    return 'Master password must be at least $minLength characters.';
  }

  @override
  String get errorReplaceConfirmationRequired =>
      'Please confirm that you want to replace your local vault.';

  @override
  String errorPlatformSecurity(String detail) {
    return 'Device security service error: $detail';
  }

  @override
  String get errorFileTooLarge =>
      'Selected file exceeds the 16 MiB security limit.';

  @override
  String get errorUnexpected =>
      'An unexpected vault error occurred. Please try again.';

  @override
  String get startupErrorTitle => 'Unable to start Sahayak';

  @override
  String get startupErrorMessage =>
      'Local vault initialization failed. Tap Retry to try again.';
}
