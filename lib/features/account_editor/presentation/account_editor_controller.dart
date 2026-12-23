import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';

/// Immutable editor state tracking live validation, scanned preview, and errors.
///
/// Notice: never retains plaintext Base32 secrets in Riverpod state.
@immutable
final class AccountEditorState {
  const AccountEditorState({
    this.isSubmitting = false,
    this.isSecretValid,
    this.scannedPreview,
    this.failure,
  });

  final bool isSubmitting;
  final bool? isSecretValid;
  final ParsedOtpUriPreview? scannedPreview;
  final AppFailure? failure;

  AccountEditorState copyWith({
    bool? isSubmitting,
    bool? isSecretValid,
    bool clearSecretValidation = false,
    ParsedOtpUriPreview? scannedPreview,
    bool clearScannedPreview = false,
    AppFailure? failure,
    bool clearFailure = false,
  }) => AccountEditorState(
    isSubmitting: isSubmitting ?? this.isSubmitting,
    isSecretValid: clearSecretValidation
        ? null
        : (isSecretValid ?? this.isSecretValid),
    scannedPreview: clearScannedPreview
        ? null
        : (scannedPreview ?? this.scannedPreview),
    failure: clearFailure ? null : (failure ?? this.failure),
  );
}

final accountEditorControllerProvider =
    NotifierProvider<AccountEditorController, AccountEditorState>(
      AccountEditorController.new,
    );

/// Coordinates QR scanning, Photo Picker QR decoding, live Rust Base32
/// validation, manual account creation, and non-secret metadata edits.
final class AccountEditorController extends Notifier<AccountEditorState> {
  @override
  AccountEditorState build() => const AccountEditorState();

  void reset() => state = const AccountEditorState();

  /// Live-validates a Base32 string synchronously in Rust without storing it.
  bool validateBase32Live(String rawSecret) {
    if (rawSecret.trim().isEmpty) {
      state = state.copyWith(clearSecretValidation: true, clearFailure: true);
      return false;
    }
    final valid = ref
        .read(vaultBridgeClientProvider)
        .validateBase32Secret(rawSecret: rawSecret);
    state = state.copyWith(isSecretValid: valid, clearFailure: true);
    return valid;
  }

  /// Parses an `otpauth://` URI inside Rust and surfaces a secret-free preview.
  Future<ParsedOtpUriPreview?> previewScannedUri(String rawUri) async {
    state = state.copyWith(isSubmitting: true, clearFailure: true);
    try {
      final preview = await ref
          .read(vaultBridgeClientProvider)
          .previewOtpauthUri(uri: rawUri);
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        scannedPreview: preview,
        clearFailure: true,
      );
      return preview;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        clearScannedPreview: true,
        failure: failure,
      );
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        clearScannedPreview: true,
        failure: const UnexpectedVaultFailure(),
      );
      return null;
    }
  }

  /// Opens the zero-permission Android System Photo Picker and decodes a QR image.
  Future<String?> pickAndDecodeQrImage() async {
    state = state.copyWith(isSubmitting: true, clearFailure: true);
    Uint8List? bytes;
    try {
      bytes = await ref
          .read(externalPickerInFlightProvider.notifier)
          .runGuarded(
            () => ref
                .read(androidSecurityChannelProvider)
                .pickQrImageViaPhotoPicker(),
          );
      if (!ref.mounted) return null;
      if (bytes == null) {
        state = state.copyWith(isSubmitting: false);
        return null;
      }

      final decoded = await ref
          .read(qrImageDecoderProvider)
          .decodeQrFromImageBytes(bytes);
      if (!ref.mounted) return null;
      if (decoded == null) {
        state = state.copyWith(
          isSubmitting: false,
          failure: const InvalidOtpUriFailure(),
        );
        return null;
      }

      final preview = await ref
          .read(vaultBridgeClientProvider)
          .previewOtpauthUri(uri: decoded);
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        scannedPreview: preview,
        clearFailure: true,
      );
      return decoded;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return null;
      state = state.copyWith(isSubmitting: false, failure: failure);
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        failure: const UnexpectedVaultFailure(),
      );
      return null;
    } finally {
      if (bytes != null) {
        bytes.fillRange(0, bytes.length, 0);
      }
    }
  }

  Future<AccountSummary?> saveFromUri(String rawUri) async {
    state = state.copyWith(isSubmitting: true, clearFailure: true);
    try {
      final paths = ref.read(vaultPathsProvider);
      final clock = ref.read(unixClockProvider);
      final summary = await ref
          .read(vaultBridgeClientProvider)
          .addAccountFromUri(
            vaultPath: paths.vaultFilePath,
            uri: rawUri,
            nowUnixS: clock(),
          );
      if (!ref.mounted) return null;
      await ref.read(vaultHomeControllerProvider.notifier).refreshAccounts();
      if (!ref.mounted) return summary;
      state = const AccountEditorState();
      return summary;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return null;
      state = state.copyWith(isSubmitting: false, failure: failure);
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        failure: const UnexpectedVaultFailure(),
      );
      return null;
    }
  }

  Future<AccountSummary?> saveManual(ManualAccountRequest request) async {
    state = state.copyWith(isSubmitting: true, clearFailure: true);
    try {
      final paths = ref.read(vaultPathsProvider);
      final clock = ref.read(unixClockProvider);
      final summary = await ref
          .read(vaultBridgeClientProvider)
          .addAccountManual(
            vaultPath: paths.vaultFilePath,
            input: request,
            nowUnixS: clock(),
          );
      if (!ref.mounted) return null;
      await ref.read(vaultHomeControllerProvider.notifier).refreshAccounts();
      if (!ref.mounted) return summary;
      state = const AccountEditorState();
      return summary;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        clearSecretValidation: true,
        failure: failure,
      );
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        clearSecretValidation: true,
        failure: const UnexpectedVaultFailure(),
      );
      return null;
    }
  }

  Future<AccountSummary?> updateMetadata(AccountMetadataUpdate update) async {
    state = state.copyWith(isSubmitting: true, clearFailure: true);
    try {
      final paths = ref.read(vaultPathsProvider);
      final clock = ref.read(unixClockProvider);
      final summary = await ref
          .read(vaultBridgeClientProvider)
          .updateAccountMetadata(
            vaultPath: paths.vaultFilePath,
            input: update,
            nowUnixS: clock(),
          );
      if (!ref.mounted) return null;
      await ref.read(vaultHomeControllerProvider.notifier).refreshAccounts();
      if (!ref.mounted) return summary;
      state = const AccountEditorState();
      return summary;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return null;
      state = state.copyWith(isSubmitting: false, failure: failure);
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        failure: const UnexpectedVaultFailure(),
      );
      return null;
    }
  }
}
