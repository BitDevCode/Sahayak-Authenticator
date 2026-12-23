import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// Application display name
  ///
  /// In en, this message translates to:
  /// **'Sahayak'**
  String get appTitle;

  /// No description provided for @navVault.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get navVault;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @actionAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get actionAddAccount;

  /// No description provided for @actionLockVault.
  ///
  /// In en, this message translates to:
  /// **'Lock vault'**
  String get actionLockVault;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get actionContinue;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionPin.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get actionPin;

  /// No description provided for @actionUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get actionUnpin;

  /// No description provided for @actionCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get actionCopyCode;

  /// No description provided for @actionNextHotpCode.
  ///
  /// In en, this message translates to:
  /// **'Generate next code'**
  String get actionNextHotpCode;

  /// No description provided for @actionRevealCode.
  ///
  /// In en, this message translates to:
  /// **'Reveal code'**
  String get actionRevealCode;

  /// No description provided for @actionHideCode.
  ///
  /// In en, this message translates to:
  /// **'Hide code'**
  String get actionHideCode;

  /// No description provided for @actionUsePassword.
  ///
  /// In en, this message translates to:
  /// **'Use master password'**
  String get actionUsePassword;

  /// No description provided for @setupTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your offline vault'**
  String get setupTitle;

  /// No description provided for @setupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your 2FA codes stay encrypted on this device with XChaCha20-Poly1305 and Argon2id. No internet permission, no cloud accounts.'**
  String get setupSubtitle;

  /// No description provided for @setupMasterPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get setupMasterPasswordLabel;

  /// No description provided for @setupConfirmPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm master password'**
  String get setupConfirmPasswordLabel;

  /// No description provided for @setupPasswordHelper.
  ///
  /// In en, this message translates to:
  /// **'Use at least 12 characters. A passphrase of 4+ words is strongly recommended.'**
  String get setupPasswordHelper;

  /// No description provided for @setupCreateVaultButton.
  ///
  /// In en, this message translates to:
  /// **'Create encrypted vault'**
  String get setupCreateVaultButton;

  /// No description provided for @setupRestoreBackupButton.
  ///
  /// In en, this message translates to:
  /// **'Restore from .sahayak backup'**
  String get setupRestoreBackupButton;

  /// No description provided for @setupPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get setupPasswordMismatch;

  /// No description provided for @setupPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Master password must be at least {minLength} characters.'**
  String setupPasswordTooShort(int minLength);

  /// No description provided for @setupStrengthWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get setupStrengthWeak;

  /// No description provided for @setupStrengthFair.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get setupStrengthFair;

  /// No description provided for @setupStrengthGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get setupStrengthGood;

  /// No description provided for @setupStrengthStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get setupStrengthStrong;

  /// No description provided for @setupStrengthLabel.
  ///
  /// In en, this message translates to:
  /// **'Password strength: {strength}'**
  String setupStrengthLabel(String strength);

  /// No description provided for @setupShowPasswordTooltip.
  ///
  /// In en, this message translates to:
  /// **'Toggle password visibility'**
  String get setupShowPasswordTooltip;

  /// No description provided for @lockTitle.
  ///
  /// In en, this message translates to:
  /// **'Vault locked'**
  String get lockTitle;

  /// No description provided for @lockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your master password or use biometrics to decrypt your codes.'**
  String get lockSubtitle;

  /// No description provided for @lockPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get lockPasswordLabel;

  /// No description provided for @lockUnlockButton.
  ///
  /// In en, this message translates to:
  /// **'Unlock vault'**
  String get lockUnlockButton;

  /// No description provided for @lockUnlockingButton.
  ///
  /// In en, this message translates to:
  /// **'Unlocking vault…'**
  String get lockUnlockingButton;

  /// No description provided for @lockBiometricButton.
  ///
  /// In en, this message translates to:
  /// **'Unlock with biometrics'**
  String get lockBiometricButton;

  /// No description provided for @lockBiometricPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock Sahayak'**
  String get lockBiometricPromptTitle;

  /// No description provided for @lockBiometricPromptSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your identity to unlock your 2FA vault'**
  String get lockBiometricPromptSubtitle;

  /// No description provided for @lockKeyInvalidatedBanner.
  ///
  /// In en, this message translates to:
  /// **'Device biometrics changed. Unlock once with your master password, then re-enable biometric unlock in Settings.'**
  String get lockKeyInvalidatedBanner;

  /// No description provided for @lockoutBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock temporarily paused'**
  String get lockoutBannerTitle;

  /// No description provided for @lockoutBannerMessage.
  ///
  /// In en, this message translates to:
  /// **'Too many failed attempts. Try again in {formattedTime}.'**
  String lockoutBannerMessage(String formattedTime);

  /// No description provided for @lockFailedAttemptsHint.
  ///
  /// In en, this message translates to:
  /// **'Incorrect master password ({count} failed attempts).'**
  String lockFailedAttemptsHint(int count);

  /// No description provided for @lockOfflineTrustFooter.
  ///
  /// In en, this message translates to:
  /// **'Offline vault · Zero network'**
  String get lockOfflineTrustFooter;

  /// No description provided for @homeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search issuer, account, or tag'**
  String get homeSearchHint;

  /// No description provided for @homeClearSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get homeClearSearchTooltip;

  /// No description provided for @homeAllTagsChip.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get homeAllTagsChip;

  /// No description provided for @homeEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No accounts yet'**
  String get homeEmptyTitle;

  /// No description provided for @homeEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap Add account to scan a QR code, import a QR image, or enter a Base32 key.'**
  String get homeEmptySubtitle;

  /// No description provided for @homeNoSearchResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching accounts'**
  String get homeNoSearchResultsTitle;

  /// No description provided for @homeNoSearchResultsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Try a different search term or clear your active tag filter.'**
  String get homeNoSearchResultsSubtitle;

  /// No description provided for @homeCodeCopiedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Code copied. Clipboard auto-clears in 30 seconds.'**
  String get homeCodeCopiedSnackbar;

  /// No description provided for @homeCodeCopiedPill.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get homeCodeCopiedPill;

  /// No description provided for @homePrivacyModeEnableTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide verification codes'**
  String get homePrivacyModeEnableTooltip;

  /// No description provided for @homePrivacyModeDisableTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show verification codes'**
  String get homePrivacyModeDisableTooltip;

  /// No description provided for @homePrivacyMaskedCode.
  ///
  /// In en, this message translates to:
  /// **'••• •••'**
  String get homePrivacyMaskedCode;

  /// No description provided for @homeHotpLabel.
  ///
  /// In en, this message translates to:
  /// **'HOTP · Counter {counter}'**
  String homeHotpLabel(int counter);

  /// No description provided for @homeCountdownSemantic.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds remaining'**
  String homeCountdownSemantic(int seconds);

  /// No description provided for @homeAccountCardSemantic.
  ///
  /// In en, this message translates to:
  /// **'{issuer}, {accountName}. Tap to copy verification code, long press for options.'**
  String homeAccountCardSemantic(String issuer, String accountName);

  /// No description provided for @homeAccountHeaderSemantic.
  ///
  /// In en, this message translates to:
  /// **'{issuer}, account {accountName}'**
  String homeAccountHeaderSemantic(String issuer, String accountName);

  /// No description provided for @homeCopyCodeSemantic.
  ///
  /// In en, this message translates to:
  /// **'Copy verification code for {issuer}, {accountName}'**
  String homeCopyCodeSemantic(String issuer, String accountName);

  /// No description provided for @homeRevealCodeSemantic.
  ///
  /// In en, this message translates to:
  /// **'Reveal hidden verification code for {issuer}, {accountName}'**
  String homeRevealCodeSemantic(String issuer, String accountName);

  /// No description provided for @homeCodeHiddenSemantic.
  ///
  /// In en, this message translates to:
  /// **'Verification code hidden. Tap to reveal.'**
  String get homeCodeHiddenSemantic;

  /// No description provided for @homeDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {issuer}?'**
  String homeDeleteConfirmTitle(String issuer);

  /// No description provided for @homeDeleteConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This removes {accountName} from your vault. Make sure you have disabled 2FA on the service or saved an encrypted backup first.'**
  String homeDeleteConfirmMessage(String accountName);

  /// No description provided for @homeAccountDeletedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Account removed from vault.'**
  String get homeAccountDeletedSnackbar;

  /// No description provided for @homeHotpAdvancedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Generated next HOTP code.'**
  String get homeHotpAdvancedSnackbar;

  /// No description provided for @editorTitleAdd.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get editorTitleAdd;

  /// No description provided for @editorTitleEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit account'**
  String get editorTitleEdit;

  /// No description provided for @editorTabScanQr.
  ///
  /// In en, this message translates to:
  /// **'Scan QR'**
  String get editorTabScanQr;

  /// No description provided for @editorTabImportImage.
  ///
  /// In en, this message translates to:
  /// **'QR image'**
  String get editorTabImportImage;

  /// No description provided for @editorTabManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get editorTabManual;

  /// No description provided for @scannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scannerTitle;

  /// No description provided for @scannerTorchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Toggle flashlight'**
  String get scannerTorchTooltip;

  /// No description provided for @scannerActionQrImage.
  ///
  /// In en, this message translates to:
  /// **'QR image'**
  String get scannerActionQrImage;

  /// No description provided for @scannerActionEnterManually.
  ///
  /// In en, this message translates to:
  /// **'Enter manually'**
  String get scannerActionEnterManually;

  /// No description provided for @scannerCameraDeniedTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera access is off'**
  String get scannerCameraDeniedTitle;

  /// No description provided for @scannerCameraUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get scannerCameraUnavailableTitle;

  /// No description provided for @scannerCameraOptionalMessage.
  ///
  /// In en, this message translates to:
  /// **'Camera access is optional. You can import a QR image from Photos or enter your Base32 secret key manually below.'**
  String get scannerCameraOptionalMessage;

  /// No description provided for @scannerGrantCameraButton.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access'**
  String get scannerGrantCameraButton;

  /// No description provided for @editorCameraHint.
  ///
  /// In en, this message translates to:
  /// **'Align QR code in frame · Offline only.'**
  String get editorCameraHint;

  /// No description provided for @editorImportImageButton.
  ///
  /// In en, this message translates to:
  /// **'Choose QR image from Photos'**
  String get editorImportImageButton;

  /// No description provided for @editorImportImageHint.
  ///
  /// In en, this message translates to:
  /// **'Uses Android System Photo Picker. Zero storage permissions required.'**
  String get editorImportImageHint;

  /// No description provided for @editorImportImageNoQrFound.
  ///
  /// In en, this message translates to:
  /// **'No valid 2FA QR code was found in the selected image.'**
  String get editorImportImageNoQrFound;

  /// No description provided for @editorIssuerLabel.
  ///
  /// In en, this message translates to:
  /// **'Issuer'**
  String get editorIssuerLabel;

  /// No description provided for @editorIssuerHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. GitHub, Proton, Fastmail'**
  String get editorIssuerHint;

  /// No description provided for @editorAccountNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get editorAccountNameLabel;

  /// No description provided for @editorAccountNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. you@example.org'**
  String get editorAccountNameHint;

  /// No description provided for @editorSecretLabel.
  ///
  /// In en, this message translates to:
  /// **'Secret key (Base32)'**
  String get editorSecretLabel;

  /// No description provided for @editorSecretHint.
  ///
  /// In en, this message translates to:
  /// **'JBSW Y3DP EHPK 3PXP'**
  String get editorSecretHint;

  /// No description provided for @editorSecretValidHelper.
  ///
  /// In en, this message translates to:
  /// **'Valid Base32 secret'**
  String get editorSecretValidHelper;

  /// No description provided for @editorSecretInvalidHelper.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid RFC 4648 Base32 secret (A–Z, 2–7)'**
  String get editorSecretInvalidHelper;

  /// No description provided for @editorPasteSecretTooltip.
  ///
  /// In en, this message translates to:
  /// **'Paste secret key'**
  String get editorPasteSecretTooltip;

  /// No description provided for @editorTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags (comma-separated)'**
  String get editorTagsLabel;

  /// No description provided for @editorTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Work, Finance, Recovery'**
  String get editorTagsHint;

  /// No description provided for @editorAdvancedToggle.
  ///
  /// In en, this message translates to:
  /// **'Advanced OTP parameters'**
  String get editorAdvancedToggle;

  /// No description provided for @editorOtpTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get editorOtpTypeLabel;

  /// No description provided for @editorOtpTypeTotp.
  ///
  /// In en, this message translates to:
  /// **'Time-based (TOTP)'**
  String get editorOtpTypeTotp;

  /// No description provided for @editorOtpTypeHotp.
  ///
  /// In en, this message translates to:
  /// **'Counter-based (HOTP)'**
  String get editorOtpTypeHotp;

  /// No description provided for @editorAlgorithmLabel.
  ///
  /// In en, this message translates to:
  /// **'Hash algorithm'**
  String get editorAlgorithmLabel;

  /// No description provided for @editorDigitsLabel.
  ///
  /// In en, this message translates to:
  /// **'Digits'**
  String get editorDigitsLabel;

  /// No description provided for @editorPeriodLabel.
  ///
  /// In en, this message translates to:
  /// **'Period (seconds)'**
  String get editorPeriodLabel;

  /// No description provided for @editorCounterLabel.
  ///
  /// In en, this message translates to:
  /// **'Initial counter'**
  String get editorCounterLabel;

  /// No description provided for @editorSaveAccountButton.
  ///
  /// In en, this message translates to:
  /// **'Save account'**
  String get editorSaveAccountButton;

  /// No description provided for @editorUpdateAccountButton.
  ///
  /// In en, this message translates to:
  /// **'Update details'**
  String get editorUpdateAccountButton;

  /// No description provided for @editorRequiredFieldError.
  ///
  /// In en, this message translates to:
  /// **'This field is required.'**
  String get editorRequiredFieldError;

  /// No description provided for @editorInvalidNumberError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid positive number.'**
  String get editorInvalidNumberError;

  /// No description provided for @editorSecretClearedOnFailureNote.
  ///
  /// In en, this message translates to:
  /// **'For your security, the secret key was cleared. Re-enter it to try saving again.'**
  String get editorSecretClearedOnFailureNote;

  /// No description provided for @editorAccountAddedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Account added to vault.'**
  String get editorAccountAddedSnackbar;

  /// No description provided for @editorAccountUpdatedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Account details updated.'**
  String get editorAccountUpdatedSnackbar;

  /// No description provided for @editorScannedPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm scanned account'**
  String get editorScannedPreviewTitle;

  /// No description provided for @editorScannedPreviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{otpType} · {algorithm} · {digits} digits'**
  String editorScannedPreviewSubtitle(
    String otpType,
    String algorithm,
    int digits,
  );

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSectionSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSectionSecurity;

  /// No description provided for @settingsSectionBackup.
  ///
  /// In en, this message translates to:
  /// **'Encrypted Backup (.sahayak)'**
  String get settingsSectionBackup;

  /// No description provided for @settingsSectionManageData.
  ///
  /// In en, this message translates to:
  /// **'Manage Your Data'**
  String get settingsSectionManageData;

  /// No description provided for @settingsSectionAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsSectionAppearance;

  /// No description provided for @settingsSectionSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get settingsSectionSupport;

  /// No description provided for @settingsSectionShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get settingsSectionShare;

  /// No description provided for @settingsSectionAbout.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Audit'**
  String get settingsSectionAbout;

  /// No description provided for @settingsBiometricTitle.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock'**
  String get settingsBiometricTitle;

  /// No description provided for @settingsBiometricSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock with device biometrics via Android Keystore.'**
  String get settingsBiometricSubtitle;

  /// No description provided for @settingsBiometricUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Strong biometrics are not available or enrolled on this device.'**
  String get settingsBiometricUnavailable;

  /// No description provided for @settingsBiometricPromptEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable biometric unlock'**
  String get settingsBiometricPromptEnableTitle;

  /// No description provided for @settingsBiometricPromptEnableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your biometrics to bind this vault to hardware keystore'**
  String get settingsBiometricPromptEnableSubtitle;

  /// No description provided for @settingsBiometricEnabledSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock enabled.'**
  String get settingsBiometricEnabledSnackbar;

  /// No description provided for @settingsBiometricDisabledSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock disabled and vault re-sealed.'**
  String get settingsBiometricDisabledSnackbar;

  /// No description provided for @settingsAutoLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-lock timeout'**
  String get settingsAutoLockTitle;

  /// No description provided for @settingsAutoLockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Lock vault automatically after inactivity.'**
  String get settingsAutoLockSubtitle;

  /// No description provided for @settingsAutoLockImmediate.
  ///
  /// In en, this message translates to:
  /// **'Immediate'**
  String get settingsAutoLockImmediate;

  /// No description provided for @settingsAutoLock30Sec.
  ///
  /// In en, this message translates to:
  /// **'30 seconds'**
  String get settingsAutoLock30Sec;

  /// No description provided for @settingsAutoLock1Min.
  ///
  /// In en, this message translates to:
  /// **'1 minute'**
  String get settingsAutoLock1Min;

  /// No description provided for @settingsAutoLock5Min.
  ///
  /// In en, this message translates to:
  /// **'5 minutes'**
  String get settingsAutoLock5Min;

  /// No description provided for @settingsHideCodesTitle.
  ///
  /// In en, this message translates to:
  /// **'Hide codes'**
  String get settingsHideCodesTitle;

  /// No description provided for @settingsHideCodesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Mask digits until tapped; auto-hides after 5 seconds.'**
  String get settingsHideCodesSubtitle;

  /// No description provided for @settingsLocalBackupsSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Local backups & offline sync'**
  String get settingsLocalBackupsSyncTitle;

  /// No description provided for @settingsLocalBackupsSyncSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Store encrypted .sahayak files in any synced folder.'**
  String get settingsLocalBackupsSyncSubtitle;

  /// No description provided for @settingsChangePasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Change master password'**
  String get settingsChangePasswordTitle;

  /// No description provided for @settingsChangePasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Re-encrypt your vault with a new master password.'**
  String get settingsChangePasswordSubtitle;

  /// No description provided for @settingsCurrentPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Current master password'**
  String get settingsCurrentPasswordLabel;

  /// No description provided for @settingsNewPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'New master password'**
  String get settingsNewPasswordLabel;

  /// No description provided for @settingsConfirmNewPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm new master password'**
  String get settingsConfirmNewPasswordLabel;

  /// No description provided for @settingsPasswordChangedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Master password updated.'**
  String get settingsPasswordChangedSnackbar;

  /// No description provided for @settingsExportBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Export encrypted backup'**
  String get settingsExportBackupTitle;

  /// No description provided for @settingsExportBackupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Save a portable encrypted .sahayak backup file.'**
  String get settingsExportBackupSubtitle;

  /// No description provided for @settingsExportConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm master password'**
  String get settingsExportConfirmTitle;

  /// No description provided for @settingsExportConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Enter your master password to seal a portable encrypted .sahayak backup.'**
  String get settingsExportConfirmBody;

  /// No description provided for @settingsExportSuccessSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup saved successfully.'**
  String get settingsExportSuccessSnackbar;

  /// No description provided for @settingsImportBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Import / restore backup'**
  String get settingsImportBackupTitle;

  /// No description provided for @settingsImportBackupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Inspect a .sahayak backup and Merge or Replace.'**
  String get settingsImportBackupSubtitle;

  /// No description provided for @settingsImportPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Decrypt backup file'**
  String get settingsImportPasswordTitle;

  /// No description provided for @settingsImportPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Backup master password'**
  String get settingsImportPasswordLabel;

  /// No description provided for @settingsRestoreModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose restore strategy'**
  String get settingsRestoreModeTitle;

  /// No description provided for @settingsRestoreSummary.
  ///
  /// In en, this message translates to:
  /// **'Found {incomingTotal} accounts ({newAccounts} new, {conflictCount} conflicts).'**
  String settingsRestoreSummary(
    int incomingTotal,
    int newAccounts,
    int conflictCount,
  );

  /// No description provided for @settingsRestoreModeMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge into current vault'**
  String get settingsRestoreModeMerge;

  /// No description provided for @settingsRestoreModeMergeDesc.
  ///
  /// In en, this message translates to:
  /// **'Adds new accounts and lets you resolve any conflicts per account.'**
  String get settingsRestoreModeMergeDesc;

  /// No description provided for @settingsRestoreModeReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace current vault'**
  String get settingsRestoreModeReplace;

  /// No description provided for @settingsRestoreModeReplaceDesc.
  ///
  /// In en, this message translates to:
  /// **'Overwrites all local accounts with the backup. Requires explicit confirmation.'**
  String get settingsRestoreModeReplaceDesc;

  /// No description provided for @settingsRestoreReplaceWarning.
  ///
  /// In en, this message translates to:
  /// **'This will permanently overwrite your current local vault and remove its local biometric binding.'**
  String get settingsRestoreReplaceWarning;

  /// No description provided for @settingsRestoreReplaceConfirmCheck.
  ///
  /// In en, this message translates to:
  /// **'I understand my current local vault will be replaced.'**
  String get settingsRestoreReplaceConfirmCheck;

  /// No description provided for @settingsConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Resolve account conflicts'**
  String get settingsConflictTitle;

  /// No description provided for @settingsConflictKeepLocal.
  ///
  /// In en, this message translates to:
  /// **'Keep local'**
  String get settingsConflictKeepLocal;

  /// No description provided for @settingsConflictUseIncoming.
  ///
  /// In en, this message translates to:
  /// **'Use backup'**
  String get settingsConflictUseIncoming;

  /// No description provided for @settingsConflictKeepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep both'**
  String get settingsConflictKeepBoth;

  /// No description provided for @settingsRestoreSuccessSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Backup restored ({count} accounts active).'**
  String settingsRestoreSuccessSnackbar(int count);

  /// No description provided for @settingsThemeTitle.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsThemeTitle;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeAmoled.
  ///
  /// In en, this message translates to:
  /// **'AMOLED Black'**
  String get settingsThemeAmoled;

  /// No description provided for @settingsDynamicColorTitle.
  ///
  /// In en, this message translates to:
  /// **'Material You dynamic color'**
  String get settingsDynamicColorTitle;

  /// No description provided for @settingsDynamicColorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Adapt accents from device wallpaper on Android 12+.'**
  String get settingsDynamicColorSubtitle;

  /// No description provided for @settingsSearchPositionTitle.
  ///
  /// In en, this message translates to:
  /// **'Search bar position'**
  String get settingsSearchPositionTitle;

  /// No description provided for @settingsSearchPositionTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get settingsSearchPositionTop;

  /// No description provided for @settingsSearchPositionBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get settingsSearchPositionBottom;

  /// No description provided for @settingsDigitStyleTitle.
  ///
  /// In en, this message translates to:
  /// **'Digit style'**
  String get settingsDigitStyleTitle;

  /// No description provided for @settingsDigitStyleGrouped.
  ///
  /// In en, this message translates to:
  /// **'Grouped (123 456)'**
  String get settingsDigitStyleGrouped;

  /// No description provided for @settingsDigitStyleContinuous.
  ///
  /// In en, this message translates to:
  /// **'Continuous (123456)'**
  String get settingsDigitStyleContinuous;

  /// No description provided for @settingsSortOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'Sorting'**
  String get settingsSortOrderTitle;

  /// No description provided for @settingsSortOrderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Order accounts in your vault list.'**
  String get settingsSortOrderSubtitle;

  /// No description provided for @settingsSortIssuerAsc.
  ///
  /// In en, this message translates to:
  /// **'Issuer (A–Z)'**
  String get settingsSortIssuerAsc;

  /// No description provided for @settingsSortIssuerDesc.
  ///
  /// In en, this message translates to:
  /// **'Issuer (Z–A)'**
  String get settingsSortIssuerDesc;

  /// No description provided for @settingsSortAccountAsc.
  ///
  /// In en, this message translates to:
  /// **'Account (A–Z)'**
  String get settingsSortAccountAsc;

  /// No description provided for @settingsAnimateCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Animate code change'**
  String get settingsAnimateCodeTitle;

  /// No description provided for @settingsAnimateCodeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Subtle transition when verification codes roll over to a new period.'**
  String get settingsAnimateCodeSubtitle;

  /// No description provided for @settingsDensityTitle.
  ///
  /// In en, this message translates to:
  /// **'Card density'**
  String get settingsDensityTitle;

  /// No description provided for @settingsDensityComfortable.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get settingsDensityComfortable;

  /// No description provided for @settingsDensityCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get settingsDensityCompact;

  /// No description provided for @settingsPrivacyToggleTitle.
  ///
  /// In en, this message translates to:
  /// **'Mask codes by default'**
  String get settingsPrivacyToggleTitle;

  /// No description provided for @settingsPrivacyToggleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Require tapping an account card to reveal its digits.'**
  String get settingsPrivacyToggleSubtitle;

  /// No description provided for @settingsHowToUseTitle.
  ///
  /// In en, this message translates to:
  /// **'How to use'**
  String get settingsHowToUseTitle;

  /// No description provided for @settingsHowToUseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Offline guide to QR scanning, biometrics, backups, and device transfers.'**
  String get settingsHowToUseSubtitle;

  /// No description provided for @settingsFeedbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Feedback & bug reports'**
  String get settingsFeedbackTitle;

  /// No description provided for @settingsFeedbackSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open GitHub Issues in your browser to report bugs or request features.'**
  String get settingsFeedbackSubtitle;

  /// No description provided for @settingsCopyDiagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic info'**
  String get settingsCopyDiagnosticsTitle;

  /// No description provided for @settingsCopyDiagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Copy non-sensitive app and device configuration for bug reports. Never includes vault data or secrets.'**
  String get settingsCopyDiagnosticsSubtitle;

  /// No description provided for @settingsDiagnosticsCopiedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic info copied (no vault data or secrets included).'**
  String get settingsDiagnosticsCopiedSnackbar;

  /// No description provided for @settingsInviteFriendTitle.
  ///
  /// In en, this message translates to:
  /// **'Invite a friend'**
  String get settingsInviteFriendTitle;

  /// No description provided for @settingsInviteFriendSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Share Sahayak\'s open-source repository via Android\'s share sheet.'**
  String get settingsInviteFriendSubtitle;

  /// No description provided for @settingsInviteFriendSubject.
  ///
  /// In en, this message translates to:
  /// **'Sahayak — Offline Open-Source 2FA Authenticator'**
  String get settingsInviteFriendSubject;

  /// No description provided for @settingsInviteFriendMessage.
  ///
  /// In en, this message translates to:
  /// **'Check out Sahayak, an offline-first, open-source 2FA authenticator for Android with a pure Rust cryptographic core and zero internet permission: https://github.com/BitDevCode/Sahayak-Authenticator'**
  String get settingsInviteFriendMessage;

  /// No description provided for @settingsRateStarTitle.
  ///
  /// In en, this message translates to:
  /// **'Rate / star Sahayak'**
  String get settingsRateStarTitle;

  /// No description provided for @settingsRateStarSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Visit the open-source repository on GitHub.'**
  String get settingsRateStarSubtitle;

  /// No description provided for @settingsBrowserUnavailableSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Could not open link in browser.'**
  String get settingsBrowserUnavailableSnackbar;

  /// No description provided for @settingsShareUnavailableSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Could not open Android share sheet.'**
  String get settingsShareUnavailableSnackbar;

  /// No description provided for @settingsAboutTitle.
  ///
  /// In en, this message translates to:
  /// **'Sahayak v{version} (GPL-3.0)'**
  String settingsAboutTitle(String version);

  /// No description provided for @settingsAboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Zero INTERNET permission · Zero telemetry · Pure RustCrypto core'**
  String get settingsAboutSubtitle;

  /// No description provided for @settingsAuditSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Cryptography & Privacy Audit'**
  String get settingsAuditSheetTitle;

  /// No description provided for @settingsAuditSheetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Offline security guarantees enforced by the pure Rust core.'**
  String get settingsAuditSheetSubtitle;

  /// No description provided for @settingsAuditKdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Argon2id key derivation'**
  String get settingsAuditKdfTitle;

  /// No description provided for @settingsAuditKdfBody.
  ///
  /// In en, this message translates to:
  /// **'Master passwords derive a key-encryption key using Argon2id with a unique per-vault salt and automatic hardware-calibrated parameters.'**
  String get settingsAuditKdfBody;

  /// No description provided for @settingsAuditAeadTitle.
  ///
  /// In en, this message translates to:
  /// **'XChaCha20-Poly1305 AEAD'**
  String get settingsAuditAeadTitle;

  /// No description provided for @settingsAuditAeadBody.
  ///
  /// In en, this message translates to:
  /// **'Every vault payload and .sahayak backup is authenticated and encrypted with a fresh random nonce using XChaCha20-Poly1305.'**
  String get settingsAuditAeadBody;

  /// No description provided for @settingsAuditKeystoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Android Keystore biometrics'**
  String get settingsAuditKeystoreTitle;

  /// No description provided for @settingsAuditKeystoreBody.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock wraps a hardware-backed AES-256-GCM key in StrongBox or TEE that automatically invalidates if new biometrics are enrolled.'**
  String get settingsAuditKeystoreBody;

  /// No description provided for @settingsAuditOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'Zero INTERNET permission'**
  String get settingsAuditOfflineTitle;

  /// No description provided for @settingsAuditOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'Sahayak declares no network permissions, sends zero telemetry, and processes all QR decoding and TOTP/HOTP math strictly on-device.'**
  String get settingsAuditOfflineBody;

  /// No description provided for @settingsAuditLicenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Open-source GPL-3.0'**
  String get settingsAuditLicenseTitle;

  /// No description provided for @settingsAuditLicenseBody.
  ///
  /// In en, this message translates to:
  /// **'Source code and cryptographic primitives are auditable under the GNU General Public License v3.0.'**
  String get settingsAuditLicenseBody;

  /// No description provided for @howToUseTitle.
  ///
  /// In en, this message translates to:
  /// **'How to Use Sahayak'**
  String get howToUseTitle;

  /// No description provided for @howToUseAddAccountsTitle.
  ///
  /// In en, this message translates to:
  /// **'1. Adding accounts'**
  String get howToUseAddAccountsTitle;

  /// No description provided for @howToUseAddAccountsBody.
  ///
  /// In en, this message translates to:
  /// **'Tap Add account on Vault Home to open the full-screen offline QR scanner. You can toggle the flashlight, pick an existing QR screenshot via Android\'s zero-permission Photo Picker (QR image), or enter an RFC 4648 Base32 secret key manually.'**
  String get howToUseAddAccountsBody;

  /// No description provided for @howToUseCopyHideTitle.
  ///
  /// In en, this message translates to:
  /// **'2. Tap-to-copy & Hide codes'**
  String get howToUseCopyHideTitle;

  /// No description provided for @howToUseCopyHideBody.
  ///
  /// In en, this message translates to:
  /// **'Tap any account card to copy its verification code. Copied codes are flagged as sensitive on Android 13+ and cleared automatically after 30 seconds. Enable Hide codes in Security (or via the eye icon) to mask digits until tapped; revealed codes hide automatically after 5 seconds and whenever the vault locks.'**
  String get howToUseCopyHideBody;

  /// No description provided for @howToUseLockTitle.
  ///
  /// In en, this message translates to:
  /// **'3. Biometrics & auto-lock'**
  String get howToUseLockTitle;

  /// No description provided for @howToUseLockBody.
  ///
  /// In en, this message translates to:
  /// **'Enable Biometric unlock in Security to bind a hardware-backed Android Keystore key (StrongBox / TEE). Choose an Auto-lock timeout (Immediate, 30 seconds, 1 minute, or 5 minutes) to balance security and convenience. Manual Lock always locks and wipes vault memory immediately.'**
  String get howToUseLockBody;

  /// No description provided for @howToUseBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'4. Encrypted backups & offline sync'**
  String get howToUseBackupTitle;

  /// No description provided for @howToUseBackupBody.
  ///
  /// In en, this message translates to:
  /// **'Export an encrypted .sahayak backup via Manage Your Data. Your master password is required to seal the file, and device-local biometric keys are stripped automatically. To sync across devices without giving Sahayak internet access, save backups into a Syncthing or Nextcloud local folder via Android SAF.'**
  String get howToUseBackupBody;

  /// No description provided for @howToUseTransferTitle.
  ///
  /// In en, this message translates to:
  /// **'5. Transferring to a new device'**
  String get howToUseTransferTitle;

  /// No description provided for @howToUseTransferBody.
  ///
  /// In en, this message translates to:
  /// **'Copy your encrypted .sahayak file to the new device (USB, Syncthing, or local storage), install Sahayak, and choose Restore from .sahayak backup on first launch—or use Import / restore backup in Settings to Merge or Replace an existing vault.'**
  String get howToUseTransferBody;

  /// No description provided for @errorVaultAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'A vault already exists on this device.'**
  String get errorVaultAlreadyExists;

  /// No description provided for @errorVaultNotFound.
  ///
  /// In en, this message translates to:
  /// **'No vault file was found.'**
  String get errorVaultNotFound;

  /// No description provided for @errorVaultLocked.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault first to perform this action.'**
  String get errorVaultLocked;

  /// No description provided for @errorAuthenticationFailed.
  ///
  /// In en, this message translates to:
  /// **'Incorrect master password.'**
  String get errorAuthenticationFailed;

  /// No description provided for @errorLockedOut.
  ///
  /// In en, this message translates to:
  /// **'Vault is temporarily locked out for {seconds}s.'**
  String errorLockedOut(int seconds);

  /// No description provided for @errorIntegrityCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Vault integrity verification failed. The file may be corrupted or tampered with.'**
  String get errorIntegrityCheckFailed;

  /// No description provided for @errorUnsupportedVaultVersion.
  ///
  /// In en, this message translates to:
  /// **'This backup uses unsupported vault format version {version}.'**
  String errorUnsupportedVaultVersion(int version);

  /// No description provided for @errorUnsupportedCipher.
  ///
  /// In en, this message translates to:
  /// **'This vault uses an unsupported encryption cipher.'**
  String get errorUnsupportedCipher;

  /// No description provided for @errorMalformedEnvelope.
  ///
  /// In en, this message translates to:
  /// **'The selected file is not a valid .sahayak vault.'**
  String get errorMalformedEnvelope;

  /// No description provided for @errorBiometricUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Biometric unlock is unavailable for this vault.'**
  String get errorBiometricUnavailable;

  /// No description provided for @errorInvalidOtpUri.
  ///
  /// In en, this message translates to:
  /// **'Invalid otpauth:// QR code.'**
  String get errorInvalidOtpUri;

  /// No description provided for @errorInvalidBase32Secret.
  ///
  /// In en, this message translates to:
  /// **'Invalid Base32 secret key.'**
  String get errorInvalidBase32Secret;

  /// No description provided for @errorInvalidAccountParameters.
  ///
  /// In en, this message translates to:
  /// **'Please check the account parameters and try again.'**
  String get errorInvalidAccountParameters;

  /// No description provided for @errorAccountNotFound.
  ///
  /// In en, this message translates to:
  /// **'That account could not be found.'**
  String get errorAccountNotFound;

  /// No description provided for @errorWeakPassword.
  ///
  /// In en, this message translates to:
  /// **'Master password must be at least {minLength} characters.'**
  String errorWeakPassword(int minLength);

  /// No description provided for @errorReplaceConfirmationRequired.
  ///
  /// In en, this message translates to:
  /// **'Please confirm that you want to replace your local vault.'**
  String get errorReplaceConfirmationRequired;

  /// No description provided for @errorPlatformSecurity.
  ///
  /// In en, this message translates to:
  /// **'Device security service error: {detail}'**
  String errorPlatformSecurity(String detail);

  /// No description provided for @errorFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Selected file exceeds the 16 MiB security limit.'**
  String get errorFileTooLarge;

  /// No description provided for @errorUnexpected.
  ///
  /// In en, this message translates to:
  /// **'An unexpected vault error occurred. Please try again.'**
  String get errorUnexpected;

  /// No description provided for @startupErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to start Sahayak'**
  String get startupErrorTitle;

  /// No description provided for @startupErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Local vault initialization failed. Tap Retry to try again.'**
  String get startupErrorMessage;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
