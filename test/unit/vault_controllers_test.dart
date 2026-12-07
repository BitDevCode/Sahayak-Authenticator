import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/auth_lock/domain/vault_session_state.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/settings_backup_controller.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_setup/domain/password_strength.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_vault_bridge_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> createContainer({
    required FakeVaultBridgeClient bridge,
    required FakeAndroidSecurityChannel security,
    FakeQrImageDecoder? qrDecoder,
    int Function()? clock,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        vaultPathsProvider.overrideWithValue(
          const VaultPaths(
            vaultFilePath: '/tmp/test_vault.sahayak',
            backoffStatePath: '/tmp/test_backoff.json',
          ),
        ),
        vaultBridgeClientProvider.overrideWithValue(bridge),
        androidSecurityChannelProvider.overrideWithValue(security),
        qrImageDecoderProvider.overrideWithValue(
          qrDecoder ?? FakeQrImageDecoder(),
        ),
        unixClockProvider.overrideWithValue(clock ?? () => 1765000000),
      ],
    );
  }

  group('Domain pure helpers', () {
    test('PasswordStrengthEvaluator enforces 12-char minimum and tiers', () {
      expect(
        PasswordStrengthEvaluator.evaluate('short1!').level,
        PasswordStrengthLevel.weak,
      );
      expect(
        PasswordStrengthEvaluator.evaluate('short1!').meetsMinLength,
        isFalse,
      );
      expect(
        PasswordStrengthEvaluator.evaluate('abcdefghijkl').level,
        PasswordStrengthLevel.fair,
      );
      expect(
        PasswordStrengthEvaluator.evaluate('CorrectHorseBattery99!').level,
        PasswordStrengthLevel.strong,
      );
    });

    test('formatGroupedOtpCode groups 6-digit and 8-digit OTPs cleanly', () {
      expect(formatGroupedOtpCode('482910'), '482 910');
      expect(formatGroupedOtpCode('48291034'), '4829 1034');
      expect(formatBackoffDuration(45), '45s');
      expect(formatBackoffDuration(125), '2m 05s');
    });

    test(
      'computeTotpCountdown counts down in pure Dart and detects period rollover',
      () {
        const syncedOtp = LiveOtp(
          accountId: 'a1',
          formattedCode: '482 910',
          rawCode: '482910',
          periodSeconds: 30,
          remainingSeconds: 6,
          progress: 6 / 30,
          isExpiringSoon: false,
        );
        // 1765000014 % 30 == 24 -> 6s remaining.
        const syncedAt = 1765000014;

        final atSync = computeTotpCountdown(
          liveOtp: syncedOtp,
          periodSeconds: 30,
          syncedAtUnixS: syncedAt,
          nowUnixS: syncedAt,
        );
        expect(atSync.remainingSeconds, 6);
        expect(atSync.isExpiringSoon, isFalse);

        final twoSecondsLater = computeTotpCountdown(
          liveOtp: syncedOtp,
          periodSeconds: 30,
          syncedAtUnixS: syncedAt,
          nowUnixS: syncedAt + 2,
        );
        expect(twoSecondsLater.remainingSeconds, 4);
        expect(twoSecondsLater.isExpiringSoon, isTrue);

        const state = VaultHomeState(
          items: [
            AccountOtpView(
              account: AccountSummary(
                id: 'a1',
                issuer: 'GitHub',
                accountName: 'bitdevcode',
                otpType: VaultOtpType.totp,
                algorithm: VaultHashAlgorithm.sha1,
                digits: 6,
                period: 30,
                counter: 0,
                tags: [],
                pinned: false,
                updatedAt: syncedAt,
              ),
              liveOtp: syncedOtp,
            ),
          ],
          availableTags: [],
          syncedAtUnixS: syncedAt,
        );
        expect(state.needsOtpRolloverRefresh(syncedAt + 5), isFalse);
        expect(state.needsOtpRolloverRefresh(syncedAt + 6), isTrue);
      },
    );
  });

  group('VaultSessionController & lifecycle lock', () {
    test('5 consecutive wrong passwords trigger exponential lockout', () async {
      final bridge = FakeVaultBridgeClient(
        exists: true,
        masterPassword: 'super-secret-passphrase',
      );
      final security = FakeAndroidSecurityChannel();
      final container = await createContainer(
        bridge: bridge,
        security: security,
      );
      addTearDown(container.dispose);

      await container.read(vaultSessionProvider.future);
      final notifier = container.read(vaultSessionProvider.notifier);

      for (var i = 1; i <= 4; i++) {
        final failure = await notifier.unlockWithPassword('wrong-$i');
        expect(failure, isA<AuthenticationFailedFailure>());
        expect(
          container.read(vaultSessionProvider).value?.isLockedOut,
          isFalse,
        );
      }

      final fifth = await notifier.unlockWithPassword('wrong-5');
      expect(fifth, isA<AuthenticationFailedFailure>());
      final session = container.read(vaultSessionProvider).value!;
      expect(session.isLockedOut, isTrue);
      expect(session.lockoutRemainingSeconds, 30);
    });

    test(
      'biometric key_invalidated sets banner flag and requires master password',
      () async {
        final bridge = FakeVaultBridgeClient(
          exists: true,
          biometricSlotPresent: true,
        );
        final security = FakeAndroidSecurityChannel(
          nextBiometricUnlockOutcome: const BiometricOutcome(
            status: BiometricOutcomeStatus.keyInvalidated,
          ),
        );
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container
            .read(vaultSessionProvider.notifier)
            .unlockWithBiometrics(
              promptTitle: 'Unlock',
              promptSubtitle: 'Verify',
              negativeButtonText: 'Password',
            );

        final session = container.read(vaultSessionProvider).value!;
        expect(session.biometricKeyInvalidated, isTrue);
        expect(session.canUseBiometrics, isFalse);
        expect(session.isUnlocked, isFalse);
      },
    );

    test(
      'lockAndPurgeUnlockedProviders locks Rust, clears clipboard, and purges filters',
      () async {
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          initialAccounts: const [
            AccountSummary(
              id: 'a1',
              issuer: 'GitHub',
              accountName: 'bitdevcode',
              otpType: VaultOtpType.totp,
              algorithm: VaultHashAlgorithm.sha1,
              digits: 6,
              period: 30,
              counter: 0,
              tags: ['Work'],
              pinned: false,
              updatedAt: 1765000000,
            ),
          ],
        );
        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container.read(vaultHomeControllerProvider.future);
        container.read(searchQueryProvider.notifier).setQuery('GitHub');
        container.read(selectedTagProvider.notifier).select('Work');
        container.read(revealedAccountIdsProvider.notifier).toggle('a1');

        await lockAndPurgeUnlockedProviders(container);

        expect(bridge.lockCallCount, 1);
        expect(security.clearClipboardCallCount, 1);
        expect(container.read(vaultSessionProvider).value?.isUnlocked, isFalse);
        expect(container.read(searchQueryProvider), isEmpty);
        expect(container.read(selectedTagProvider), isNull);
        expect(container.read(revealedAccountIdsProvider), isEmpty);
      },
    );

    test(
      'Unlock -> Lock -> Re-unlock -> TOTP rollover succeeds with zero VaultLockedFailure and zero intermediate FFI calls',
      () async {
        // 1765000018 % 30 == 28 -> 2 seconds remaining before step rollover at 1765000020.
        var nowUnixS = 1765000018;
        final bridge = FakeVaultBridgeClient(
          exists: true,
          dynamicTotpCodes: true,
          initialAccounts: const [
            AccountSummary(
              id: 'a1',
              issuer: 'GitHub',
              accountName: 'bitdevcode',
              otpType: VaultOtpType.totp,
              algorithm: VaultHashAlgorithm.sha1,
              digits: 6,
              period: 30,
              counter: 0,
              tags: ['Work'],
              pinned: false,
              updatedAt: 1765000000,
            ),
          ],
        );
        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
          clock: () => nowUnixS,
        );
        addTearDown(container.dispose);

        // Keep providers subscribed like a mounted widget tree.
        final homeSub = container.listen(
          vaultHomeControllerProvider,
          (_, _) {},
        );
        final clockSub = container.listen(totpClockProvider, (_, _) {});
        addTearDown(homeSub.close);
        addTearDown(clockSub.close);

        await container.read(vaultSessionProvider.future);
        final sessionNotifier = container.read(vaultSessionProvider.notifier);

        // 1. Initial unlock.
        expect(
          await sessionNotifier.unlockWithPassword('correct-horse-battery'),
          isNull,
        );
        final firstHome = await container.read(
          vaultHomeControllerProvider.future,
        );
        final initialCode = firstHome.items.single.liveOtp.rawCode;
        expect(firstHome.items.single.liveOtp.remainingSeconds, 2);

        // 2. Lock vault via strict teardown helper.
        await lockAndPurgeUnlockedProviders(container);
        expect(container.read(vaultSessionProvider).value?.isUnlocked, isFalse);
        expect(container.read(vaultHomeControllerProvider).hasError, isFalse);

        // 3. Re-unlock with password and verify zero VaultLockedFailure errors.
        expect(
          await sessionNotifier.unlockWithPassword('correct-horse-battery'),
          isNull,
        );
        final secondHome = await container.read(
          vaultHomeControllerProvider.future,
        );
        expect(container.read(vaultHomeControllerProvider).hasError, isFalse);
        expect(secondHome.items.single.liveOtp.rawCode, initialCode);

        final listCallsAfterReunlock = bridge.listAccountsCallCount;
        final otpCallsAfterReunlock = bridge.computeLiveOtpsCallCount;

        // 4. Advance 1s inside the same TOTP step: zero Rust FFI calls.
        nowUnixS = 1765000019;
        container.read(totpClockProvider.notifier).syncNow();
        await Future<void>.delayed(Duration.zero);
        expect(bridge.computeLiveOtpsCallCount, otpCallsAfterReunlock);
        expect(bridge.listAccountsCallCount, listCallsAfterReunlock);

        // 5. Advance across the 30s TOTP boundary: refreshes live OTPs only.
        nowUnixS = 1765000020;
        container.read(totpClockProvider.notifier).syncNow();
        await Future<void>.delayed(Duration.zero);

        expect(bridge.computeLiveOtpsCallCount, otpCallsAfterReunlock + 1);
        expect(bridge.listAccountsCallCount, listCallsAfterReunlock);

        final rolledOver = container.read(vaultHomeControllerProvider).value!;
        expect(rolledOver.items.single.liveOtp.rawCode, isNot(initialCode));
        expect(rolledOver.items.single.liveOtp.remainingSeconds, 30);
      },
    );
  });

  group('SettingsBackupController & AccountEditorController', () {
    test(
      'disabling biometrics deletes Keystore key before calling Rust disableBiometricSlot',
      () async {
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          biometricSlotPresent: true,
        );
        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        final failure = await container
            .read(settingsBackupControllerProvider.notifier)
            .setBiometricsEnabled(
              enabled: false,
              promptTitle: 'Bio',
              promptSubtitle: 'Sub',
              negativeButtonText: 'Cancel',
            );

        expect(failure, isNull);
        expect(security.callLog, contains('deleteBiometricKey'));
        expect(bridge.disableBiometricSlotCallCount, 1);
        expect(
          container.read(vaultSessionProvider).value?.biometricSlotPresent,
          isFalse,
        );
      },
    );

    test(
      'export backup formats timestamped filename and Replace restore cleans stale alias',
      () async {
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          biometricSlotPresent: true,
        );
        final security = FakeAndroidSecurityChannel(
          activeAlias: 'sahayak_bio_v1_old_vault',
        );
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container.read(vaultHomeControllerProvider.future);

        final settingsNotifier = container.read(
          settingsBackupControllerProvider.notifier,
        );
        final (saved, exportErr) = await settingsNotifier.exportEncryptedBackup(
          confirmMasterPassword: 'correct-horse-battery',
        );
        expect(saved, isTrue);
        expect(exportErr, isNull);
        expect(
          security.lastExportedFileName,
          matches(RegExp(r'^sahayak-backup-\d{8}-\d{4}\.sahayak$')),
        );

        // Merge restore adds incoming account.
        final (mergedStatus, mergeErr) = await settingsNotifier.executeRestore(
          backupBytes: Uint8List.fromList([1, 2, 3]),
          backupPassword: 'correct-horse-battery',
          mode: VaultRestoreMode.merge,
          confirmReplace: false,
          conflictResolutions: const [],
        );
        expect(mergeErr, isNull);
        expect(mergedStatus?.accountCount, 1);

        // Replace restore cleans up the stale biometric alias from the replaced vault.
        final (replacedStatus, replaceErr) = await settingsNotifier
            .executeRestore(
              backupBytes: Uint8List.fromList([1, 2, 3]),
              backupPassword: 'correct-horse-battery',
              mode: VaultRestoreMode.replace,
              confirmReplace: true,
              conflictResolutions: const [],
            );
        expect(replaceErr, isNull);
        expect(replacedStatus?.accountCount, 1);
        expect(security.cleanedAliases, contains('sahayak_bio_v1_old_vault'));
      },
    );

    test(
      'AccountEditorController validates Base32 live and decodes QR image via Photo Picker',
      () async {
        final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
        final security = FakeAndroidSecurityChannel()
          ..nextQrImageBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
        final decoder = FakeQrImageDecoder(
          decodedText:
              'otpauth://totp/GitHub:bitdevcode?secret=JBSWY3DPEHPK3PXP',
        );
        final container = await createContainer(
          bridge: bridge,
          security: security,
          qrDecoder: decoder,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container.read(vaultHomeControllerProvider.future);

        final editor = container.read(accountEditorControllerProvider.notifier);
        expect(editor.validateBase32Live('BAD!'), isFalse);
        expect(editor.validateBase32Live('JBSWY3DPEHPK3PXP'), isTrue);

        final uri = await editor.pickAndDecodeQrImage();
        expect(uri, isNotNull);
        expect(
          container
              .read(accountEditorControllerProvider)
              .scannedPreview
              ?.issuer,
          'GitHub',
        );

        final saved = await editor.saveFromUri(uri!);
        expect(saved?.issuer, 'GitHub');
        expect(bridge.accounts.length, 1);
      },
    );
  });
}
