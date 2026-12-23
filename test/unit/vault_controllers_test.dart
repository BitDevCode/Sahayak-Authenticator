import 'dart:async';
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
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/domain/diagnostic_info.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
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
      'lockAndPurgeUnlockedProviders preserves clipboard when clearClipboard is false (background auto-lock)',
      () async {
        final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await lockAndPurgeUnlockedProviders(container, clearClipboard: false);

        expect(bridge.lockCallCount, 1);
        expect(security.clearClipboardCallCount, 0);
        expect(container.read(vaultSessionProvider).value?.isUnlocked, isFalse);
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
      'disabling biometrics captures alias natively, commits Rust disable first, then deletes stale Keystore key',
      () async {
        final orderLog = <String>[];
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          biometricSlotPresent: true,
        )..sharedOrderLog = orderLog;
        final security = FakeAndroidSecurityChannel()
          ..sharedOrderLog = orderLog;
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
        expect(orderLog, [
          'captureActiveBiometricAliasForCleanup',
          'disableBiometricSlot',
          'commitStaleBiometricCleanup:true',
        ]);
        expect(security.callLog, isNot(contains('deleteBiometricKey')));
        expect(security.cleanedAliases, contains('sahayak_bio_v1_active'));
        expect(security.activeAlias, isNull);
        expect(bridge.disableBiometricSlotCallCount, 1);
        expect(
          container.read(vaultSessionProvider).value?.biometricSlotPresent,
          isFalse,
        );
      },
    );

    test(
      'disabling biometrics preserves Keystore key when Rust disableBiometricSlot fails',
      () async {
        final orderLog = <String>[];
        final bridge =
            FakeVaultBridgeClient(
                exists: true,
                isUnlocked: true,
                biometricSlotPresent: true,
              )
              ..sharedOrderLog = orderLog
              ..nextDisableBiometricSlotFailure = const VaultLockedFailure();
        final security = FakeAndroidSecurityChannel()
          ..sharedOrderLog = orderLog;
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

        expect(failure, isA<VaultLockedFailure>());
        expect(orderLog, [
          'captureActiveBiometricAliasForCleanup',
          'disableBiometricSlot',
          'commitStaleBiometricCleanup:false',
        ]);
        expect(security.cleanedAliases, isEmpty);
        expect(security.activeAlias, 'sahayak_bio_v1_active');
        expect(
          container.read(settingsBackupControllerProvider).isBusy,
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

        // Replace restore cleans up the stale biometric alias natively after Rust commits.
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
        expect(
          security.callLog,
          containsAllInOrder([
            'captureActiveBiometricAliasForCleanup',
            'commitStaleBiometricCleanup:true',
          ]),
        );
        expect(security.cleanedAliases, contains('sahayak_bio_v1_old_vault'));
      },
    );

    test(
      'AccountEditorController validates Base32 live, decodes QR image, and zeroes image bytes',
      () async {
        final qrBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]);
        final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
        final security = FakeAndroidSecurityChannel()
          ..nextQrImageBytes = qrBytes;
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
        expect(qrBytes.every((b) => b == 0), isTrue);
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

    test(
      'AccountEditorController zeroes QR bytes on decode failure and recovers cleanly from throwing decoder',
      () async {
        final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
        final failBytes = Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]);
        final security = FakeAndroidSecurityChannel()
          ..nextQrImageBytes = failBytes;
        final decoder = FakeQrImageDecoder();
        final container = await createContainer(
          bridge: bridge,
          security: security,
          qrDecoder: decoder,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        final editor = container.read(accountEditorControllerProvider.notifier);

        // Null decode result still scrubs image buffer and resets submitting state.
        final nullUri = await editor.pickAndDecodeQrImage();
        expect(nullUri, isNull);
        expect(failBytes.every((b) => b == 0), isTrue);
        final afterNull = container.read(accountEditorControllerProvider);
        expect(afterNull.isSubmitting, isFalse);
        expect(afterNull.failure, isA<InvalidOtpUriFailure>());

        // Unexpected non-AppFailure exception from decoder is caught cleanly and scrubs buffer.
        final throwBytes = Uint8List.fromList([0x11, 0x22, 0x33, 0x44]);
        security.nextQrImageBytes = throwBytes;
        decoder.errorToThrow = StateError('corrupt image buffer');

        final errorUri = await editor.pickAndDecodeQrImage();
        expect(errorUri, isNull);
        expect(throwBytes.every((b) => b == 0), isTrue);
        final afterThrow = container.read(accountEditorControllerProvider);
        expect(afterThrow.isSubmitting, isFalse);
        expect(afterThrow.failure, isA<UnexpectedVaultFailure>());
      },
    );
  });

  group('App preferences, formatting, sorting & diagnostics', () {
    test(
      'AppPreferencesNotifier persists all settings across container reloads',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final containerA = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(containerA.dispose);

        final notifier = containerA.read(appPreferencesProvider.notifier);
        await notifier.setThemePreference(AppThemePreference.amoled);
        await notifier.setDynamicColorEnabled(enabled: false);
        await notifier.setSearchBarPosition(SearchBarPosition.bottom);
        await notifier.setDigitStyle(OtpDigitStyle.continuous);
        await notifier.setSortOrder(AccountSortOrder.issuerDesc);
        await notifier.setAnimateCodeChange(enabled: false);
        await notifier.setHideCodes(enabled: true);
        await notifier.setAutoLockOption(AutoLockOption.thirtySeconds);
        await notifier.setCardDensity(CardDensity.compact);

        final containerB = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(containerB.dispose);

        final restored = containerB.read(appPreferencesProvider);
        expect(restored.themePreference, AppThemePreference.amoled);
        expect(restored.dynamicColorEnabled, isFalse);
        expect(restored.searchBarPosition, SearchBarPosition.bottom);
        expect(restored.digitStyle, OtpDigitStyle.continuous);
        expect(restored.sortOrder, AccountSortOrder.issuerDesc);
        expect(restored.animateCodeChange, isFalse);
        expect(restored.hideCodes, isTrue);
        expect(restored.autoLockOption, AutoLockOption.thirtySeconds);
        expect(restored.cardDensity, CardDensity.compact);
      },
    );

    test(
      'formatOtpCode, formatMaskedOtpCode, issuerMonogram, and filterAndSortAccounts cover all modes',
      () {
        expect(
          formatOtpCode('482910', digitStyle: OtpDigitStyle.grouped),
          '482 910',
        );
        expect(
          formatOtpCode('482910', digitStyle: OtpDigitStyle.continuous),
          '482910',
        );
        expect(
          formatOtpCode('48291034', digitStyle: OtpDigitStyle.grouped),
          '4829 1034',
        );
        expect(
          formatOtpCode('48291034', digitStyle: OtpDigitStyle.continuous),
          '48291034',
        );

        expect(
          formatMaskedOtpCode(digits: 6, digitStyle: OtpDigitStyle.grouped),
          '••• •••',
        );
        expect(
          formatMaskedOtpCode(digits: 6, digitStyle: OtpDigitStyle.continuous),
          '••••••',
        );
        expect(
          formatMaskedOtpCode(digits: 8, digitStyle: OtpDigitStyle.grouped),
          '•••• ••••',
        );
        expect(
          formatMaskedOtpCode(digits: 8, digitStyle: OtpDigitStyle.continuous),
          '••••••••',
        );

        expect(issuerMonogram('Proton Mail', 'a@b.org'), 'PM');
        expect(issuerMonogram('GitHub', 'dev@example.org'), 'GI');
        expect(issuerMonogram('', 'alice@example.org'), 'AE');
        expect(issuerMonogram('', ''), '?');

        AccountOtpView makeItem({
          required String id,
          required String issuer,
          required String accountName,
          bool pinned = false,
        }) => AccountOtpView(
          account: AccountSummary(
            id: id,
            issuer: issuer,
            accountName: accountName,
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: const [],
            pinned: pinned,
            updatedAt: 1765000000,
          ),
          liveOtp: LiveOtp(
            accountId: id,
            formattedCode: '123 456',
            rawCode: '123456',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
        );

        final items = [
          makeItem(id: '1', issuer: 'Zeta', accountName: 'alpha@example.org'),
          makeItem(id: '2', issuer: 'Beta', accountName: 'zulu@example.org'),
          makeItem(
            id: '3',
            issuer: 'Gamma',
            accountName: 'mid@example.org',
            pinned: true,
          ),
        ];

        final asc = filterAndSortAccounts(
          items: items,
          query: '',
          selectedTag: null,
        );
        expect(asc.map((e) => e.account.issuer).toList(), [
          'Gamma',
          'Beta',
          'Zeta',
        ]);

        final desc = filterAndSortAccounts(
          items: items,
          query: '',
          selectedTag: null,
          sortOrder: AccountSortOrder.issuerDesc,
        );
        expect(desc.map((e) => e.account.issuer).toList(), [
          'Gamma',
          'Zeta',
          'Beta',
        ]);

        final byAccount = filterAndSortAccounts(
          items: items,
          query: '',
          selectedTag: null,
          sortOrder: AccountSortOrder.accountAsc,
        );
        expect(byAccount.map((e) => e.account.accountName).toList(), [
          'mid@example.org',
          'alpha@example.org',
          'zulu@example.org',
        ]);
      },
    );

    test(
      'formatDiagnosticInfo includes non-sensitive environment metadata and zero secrets',
      () {
        final report = formatDiagnosticInfo(
          diagnostics: const DeviceDiagnostics(
            androidSdkInt: 35,
            primaryAbi: 'armeabi-v7a',
          ),
          prefs: const AppPreferences(
            themePreference: AppThemePreference.amoled,
            autoLockOption: AutoLockOption.thirtySeconds,
            privacyMaskByDefault: true,
            searchBarPosition: SearchBarPosition.bottom,
            digitStyle: OtpDigitStyle.continuous,
            sortOrder: AccountSortOrder.accountAsc,
            animateCodeChange: false,
          ),
          biometricEnabled: true,
        );

        expect(report, contains('App Version: $sahayakAppVersion'));
        expect(report, contains('Android SDK: API 35'));
        expect(report, contains('Primary ABI: armeabi-v7a'));
        expect(report, contains('Theme: amoled'));
        expect(report, contains('Auto-Lock: thirtySeconds'));
        expect(report, contains('Biometric Unlock: enabled'));
        expect(report, contains('Hide Codes: true'));
        expect(report, contains('Search Bar Position: bottom'));
        expect(report, contains('Digit Style: continuous'));
        expect(report, contains('Sort Order: accountAsc'));
        expect(report, contains('Animate Code Change: false'));
      },
    );

    test(
      'resolveIssuerAvatar maps curated brands and preserves deterministic fallback',
      () {
        final github = resolveIssuerAvatar('GitHub', 'dev@example.org');
        expect(github.monogram, 'GH');
        expect(github.isCuratedBrand, isTrue);
        expect(
          github.lightBackgroundArgb,
          isNot(equals(github.darkBackgroundArgb)),
        );

        final gitlab = resolveIssuerAvatar('GitLab', 'ops@example.org');
        expect(gitlab.monogram, 'GL');
        expect(gitlab.isCuratedBrand, isTrue);

        final aws = resolveIssuerAvatar('AWS', 'root@example.org');
        expect(aws.monogram, 'AWS');
        expect(aws.isCuratedBrand, isTrue);

        final x = resolveIssuerAvatar('X', 'handle@example.org');
        expect(x.monogram, 'X');
        expect(x.isCuratedBrand, isTrue);

        final nextcloud = resolveIssuerAvatar('Nextcloud', 'me@example.org');
        expect(nextcloud.monogram, 'NC');
        expect(nextcloud.isCuratedBrand, isTrue);

        final unknownA = resolveIssuerAvatar('Acme Corp', 'alice@example.org');
        final unknownB = resolveIssuerAvatar('  acme corp ', 'bob@example.org');
        expect(unknownA.isCuratedBrand, isFalse);
        expect(unknownA.monogram, 'AC');
        expect(unknownA.lightBackgroundArgb, unknownB.lightBackgroundArgb);
        expect(unknownA.darkBackgroundArgb, unknownB.darkBackgroundArgb);
      },
    );
  });

  group('VaultHomeController error handling & HOTP concurrency', () {
    test(
      'copyCode, togglePin, incrementHotp, and softDelete return AppFailure and map unknown errors to UnexpectedVaultFailure',
      () async {
        const hotpAccount = AccountSummary(
          id: 'h1',
          issuer: 'Yubico',
          accountName: 'admin',
          otpType: VaultOtpType.hotp,
          algorithm: VaultHashAlgorithm.sha1,
          digits: 6,
          period: 30,
          counter: 5,
          tags: [],
          pinned: false,
          updatedAt: 1765000000,
        );
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          initialAccounts: const [hotpAccount],
        );
        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container.read(vaultHomeControllerProvider.future);
        final home = container.read(vaultHomeControllerProvider.notifier);

        security.nextCopySensitiveOtpError = StateError('clipboard failed');
        expect(
          await home.copyCode(rawCode: '123456', label: 'Yubico'),
          isA<UnexpectedVaultFailure>(),
        );

        bridge.nextUpdateMetadataError = StateError('disk write error');
        expect(
          await home.togglePin(hotpAccount),
          isA<UnexpectedVaultFailure>(),
        );

        bridge.nextIncrementHotpError = const AccountNotFoundFailure();
        expect(await home.incrementHotp('h1'), isA<AccountNotFoundFailure>());
        // Counter remains 5 on failure; next advance reaches 6 (not skipped/reused).
        expect(bridge.accounts.single.counter, 5);
        expect(await home.incrementHotp('h1'), isNull);
        expect(bridge.accounts.single.counter, 6);

        bridge.nextSoftDeleteError = const VaultLockedFailure();
        expect(await home.softDelete('h1'), isA<VaultLockedFailure>());
        expect(container.read(vaultSessionProvider).value?.isUnlocked, isFalse);
      },
    );

    test(
      'incrementHotp blocks concurrent second advance for the same account',
      () async {
        const hotpAccount = AccountSummary(
          id: 'h1',
          issuer: 'HardwareKey',
          accountName: 'admin',
          otpType: VaultOtpType.hotp,
          algorithm: VaultHashAlgorithm.sha1,
          digits: 6,
          period: 30,
          counter: 0,
          tags: [],
          pinned: false,
          updatedAt: 1765000000,
        );
        final bridge = FakeVaultBridgeClient(
          exists: true,
          isUnlocked: true,
          initialAccounts: const [hotpAccount],
        );
        final completer = Completer<void>();
        bridge.incrementHotpCompleter = completer;

        final security = FakeAndroidSecurityChannel();
        final container = await createContainer(
          bridge: bridge,
          security: security,
        );
        addTearDown(container.dispose);

        await container.read(vaultSessionProvider.future);
        await container.read(vaultHomeControllerProvider.future);
        final home = container.read(vaultHomeControllerProvider.notifier);

        final first = home.incrementHotp('h1');
        expect(home.isHotpAdvancing('h1'), isTrue);

        // Second advance while first is in flight is blocked immediately.
        final secondResult = await home.incrementHotp('h1');
        expect(secondResult, isNull);
        expect(bridge.accounts.single.counter, 0);

        completer.complete();
        expect(await first, isNull);
        expect(home.isHotpAdvancing('h1'), isFalse);
        expect(bridge.accounts.single.counter, 1);
      },
    );
  });
}
