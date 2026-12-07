// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/app/sahayak_app.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/account_editor/presentation/widgets/qr_camera_scanner_view.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_vault_bridge_client.dart';

Widget _fakeQrScannerView({
  required ValueChanged<String> onUriDetected,
  required bool paused,
  required QrScannerChromeBuilder chromeBuilder,
}) => Builder(
  builder: (context) => Stack(
    key: const Key('fake_qr_scanner_viewfinder'),
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Colors.black),
      chromeBuilder(
        context,
        IconButton.filledTonal(
          key: const Key('scanner_torch_button'),
          onPressed: () {},
          icon: const Icon(Icons.flash_off),
        ),
      ),
    ],
  ),
);

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    required FakeVaultBridgeClient bridge,
    required FakeAndroidSecurityChannel security,
    double textScale = 1.0,
    Map<String, Object> initialPrefs = const {},
    int Function()? clock,
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    final prefs = await SharedPreferences.getInstance();

    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          vaultPathsProvider.overrideWithValue(
            const VaultPaths(
              vaultFilePath: '/tmp/widget_vault.sahayak',
              backoffStatePath: '/tmp/widget_backoff.json',
            ),
          ),
          vaultBridgeClientProvider.overrideWithValue(bridge),
          androidSecurityChannelProvider.overrideWithValue(security),
          qrImageDecoderProvider.overrideWithValue(FakeQrImageDecoder()),
          qrScannerViewBuilderProvider.overrideWithValue(_fakeQrScannerView),
          unixClockProvider.overrideWithValue(clock ?? () => 1765000000),
        ],
        child: const SahayakApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Vault Setup validates password, creates vault, and opens Vault Home',
    (tester) async {
      final bridge = FakeVaultBridgeClient();
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      expect(find.text('Create your offline vault'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('setup_master_password_field')),
        'CorrectHorseBattery99!',
      );
      await tester.enterText(
        find.byKey(const Key('setup_confirm_password_field')),
        'CorrectHorseBattery99!',
      );
      await tester.pump();
      expect(find.text('Password strength: Strong'), findsOneWidget);

      await tester.tap(find.byKey(const Key('setup_create_vault_button')));
      await tester.pumpAndSettle();

      expect(bridge.exists, isTrue);
      expect(bridge.isUnlocked, isTrue);
      expect(find.text('No accounts yet'), findsOneWidget);
    },
  );

  testWidgets('Lock Screen shows lockout banner and key_invalidated banner', (
    tester,
  ) async {
    final bridge = FakeVaultBridgeClient(
      exists: true,
      biometricSlotPresent: true,
      lockoutRemainingSeconds: 30,
      failedAttempts: 5,
    );
    final security = FakeAndroidSecurityChannel();

    await pumpApp(tester, bridge: bridge, security: security);

    expect(find.byKey(const Key('lock_lockout_banner')), findsOneWidget);
    expect(find.textContaining('30s'), findsOneWidget);

    // Clear lockout and trigger biometric invalidation banner.
    final element = tester.element(find.byType(SahayakApp));
    final container = ProviderScope.containerOf(element);
    bridge.lockoutRemainingSeconds = 0;
    security.nextBiometricUnlockOutcome = const BiometricOutcome(
      status: BiometricOutcomeStatus.keyInvalidated,
    );
    await container.read(vaultSessionProvider.notifier).refreshStatus();
    await tester.pump();

    await tester.tap(find.byKey(const Key('lock_biometric_button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('lock_key_invalidated_banner')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Vault Home renders grouped codes, <5s expiring ring, privacy reveal, copy, and passes 2.0x text scale',
    (tester) async {
      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-6',
            issuer: 'GitHub',
            accountName: 'bitdevcode@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: ['Work'],
            pinned: true,
            updatedAt: 1765000000,
          ),
          AccountSummary(
            id: 'acc-8',
            issuer: 'Proton',
            accountName: 'security@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha256,
            digits: 8,
            period: 30,
            counter: 0,
            tags: ['Mail'],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
        initialLiveOtps: const {
          'acc-6': LiveOtp(
            accountId: 'acc-6',
            formattedCode: '482 910',
            rawCode: '482910',
            periodSeconds: 30,
            remainingSeconds: 3,
            progress: 0.1,
            isExpiringSoon: true,
          ),
          'acc-8': LiveOtp(
            accountId: 'acc-8',
            formattedCode: '4829 1034',
            rawCode: '48291034',
            periodSeconds: 30,
            remainingSeconds: 22,
            progress: 22 / 30,
            isExpiringSoon: false,
          ),
        },
      );
      final security = FakeAndroidSecurityChannel();

      await pumpApp(
        tester,
        bridge: bridge,
        security: security,
        textScale: 2.0,
        initialPrefs: const {'sahayak_pref_privacy_mask': true},
      );

      // Verify zero overflow exceptions at 2.0x font scale.
      expect(tester.takeException(), isNull);

      // Privacy mask hides codes initially.
      expect(find.text('••• •••'), findsNWidgets(2));

      // First tap reveals the card code; second tap copies it via AndroidSecurityChannel.
      await tester.tap(find.byKey(const Key('account_card_acc-6')));
      await tester.pump();
      expect(find.text('482 910'), findsOneWidget);

      final expiringRing = tester.widget<OtpCountdownRing>(
        find.byKey(const Key('countdown_ring_acc-6')),
      );
      expect(expiringRing.isExpiringSoon, isTrue);

      await tester.tap(find.byKey(const Key('account_card_acc-6')));
      await tester.pump();
      expect(security.lastCopiedCode, '482910');
      expect(
        find.text('Code copied. Clipboard auto-clears in 30 seconds.'),
        findsOneWidget,
      );

      // Reveal 8-digit card and verify 4+4 visual grouping.
      final card8 = find.byKey(const Key('account_card_acc-8'));
      await tester.ensureVisible(card8);
      await tester.pumpAndSettle();
      await tester.tap(card8);
      await tester.pumpAndSettle();
      expect(find.text('4829 1034'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Add Account opens full-screen QR scanner by default and supports Enter manually Base32 entry',
    (tester) async {
      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();

      // Full-screen QR scanner opens directly with Back, Torch, QR image, and Enter manually.
      expect(
        find.byKey(const Key('fake_qr_scanner_viewfinder')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scanner_back_button')), findsOneWidget);
      expect(find.byKey(const Key('scanner_torch_button')), findsOneWidget);
      expect(find.byKey(const Key('scanner_qr_image_button')), findsOneWidget);
      expect(
        find.byKey(const Key('scanner_enter_manual_button')),
        findsOneWidget,
      );

      // Open Manual Base32 entry sheet from the bottom dock.
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('editor_issuer_field')),
        'Fastmail',
      );
      await tester.enterText(
        find.byKey(const Key('editor_account_name_field')),
        'user@fastmail.com',
      );
      await tester.enterText(
        find.byKey(const Key('editor_secret_field')),
        'INVALID!KEY',
      );
      await tester.pump();
      expect(
        find.text('Enter a valid RFC 4648 Base32 secret (A–Z, 2–7)'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('editor_secret_field')),
        'JBSWY3DPEHPK3PXP',
      );
      await tester.pump();
      expect(find.text('Valid Base32 secret'), findsOneWidget);

      await tester.tap(find.byKey(const Key('editor_save_button')));
      await tester.pumpAndSettle();

      expect(bridge.accounts.length, 1);
      expect(find.text('Fastmail'), findsOneWidget);
    },
  );

  testWidgets(
    'QR scanner shows optional camera fallback when permission denied while keeping QR image and Enter manually accessible',
    (tester) async {
      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel(
        nextCameraPermissionStatus: CameraPermissionStatus.denied,
      );

      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('scanner_permission_empty_state')),
        findsOneWidget,
      );
      expect(find.text('Camera access is off'), findsOneWidget);
      expect(
        find.byKey(const Key('scanner_retry_camera_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scanner_qr_image_button')), findsOneWidget);
      expect(
        find.byKey(const Key('scanner_enter_manual_button')),
        findsOneWidget,
      );

      // User is never trapped: Enter manually still works immediately.
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editor_issuer_field')), findsOneWidget);
    },
  );

  testWidgets(
    'Unlock -> Tap Lock -> Re-unlock -> Advance clock across TOTP step shows zero VaultLockedFailure errors and updates code and countdown',
    (tester) async {
      // 1765000018 % 30 == 28 -> 2 seconds remaining before rollover at 1765000020.
      var nowUnixS = 1765000018;
      final bridge = FakeVaultBridgeClient(
        exists: true,
        dynamicTotpCodes: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-1',
            issuer: 'GitHub',
            accountName: 'bitdevcode@example.org',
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

      await pumpApp(
        tester,
        bridge: bridge,
        security: security,
        clock: () => nowUnixS,
      );

      // 1. Initial unlock via LockScreen.
      await tester.enterText(
        find.byKey(const Key('lock_password_field')),
        'correct-horse-battery',
      );
      await tester.tap(find.byKey(const Key('lock_unlock_button')));
      await tester.pumpAndSettle();

      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('Unlock your vault first.'), findsNothing);
      final initialCode = tester
          .widget<Text>(find.byKey(const Key('otp_code_acc-1')))
          .data!;
      expect(
        tester
            .widget<OtpCountdownRing>(
              find.byKey(const Key('countdown_ring_acc-1')),
            )
            .remainingSeconds,
        2,
      );

      // Start in foreground (`resumed`); `inactive` alone (e.g. biometric/camera dialog) must NOT lock.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('GitHub'), findsOneWidget);
      expect(bridge.isUnlocked, isTrue);

      // Return to foreground (`resumed`) after system overlay closes.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // 2. Tap manual Lock button in AppBar -> routes immediately to LockScreen.
      await tester.tap(find.byKey(const Key('home_lock_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
      expect(find.text('Unlock your vault first.'), findsNothing);

      // 3. Re-unlock with master password -> zero "Unlock your vault first." errors.
      await tester.enterText(
        find.byKey(const Key('lock_password_field')),
        'correct-horse-battery',
      );
      await tester.tap(find.byKey(const Key('lock_unlock_button')));
      await tester.pumpAndSettle();

      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('Unlock your vault first.'), findsNothing);
      expect(
        tester
            .widget<OtpCountdownRing>(
              find.byKey(const Key('countdown_ring_acc-1')),
            )
            .remainingSeconds,
        2,
      );

      final otpCallsAfterReunlock = bridge.computeLiveOtpsCallCount;

      // 4. Advance clock 1s inside current TOTP step -> pure-Dart countdown updates to 1s with zero FFI calls.
      nowUnixS = 1765000019;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(
        tester
            .widget<OtpCountdownRing>(
              find.byKey(const Key('countdown_ring_acc-1')),
            )
            .remainingSeconds,
        1,
      );
      expect(bridge.computeLiveOtpsCallCount, otpCallsAfterReunlock);

      // 5. Advance clock across 30s TOTP boundary -> Rust refreshes OTP code & countdown resets to 30s.
      nowUnixS = 1765000020;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(bridge.computeLiveOtpsCallCount, otpCallsAfterReunlock + 1);
      expect(
        tester
            .widget<OtpCountdownRing>(
              find.byKey(const Key('countdown_ring_acc-1')),
            )
            .remainingSeconds,
        30,
      );
      final rolledOverCode = tester
          .widget<Text>(find.byKey(const Key('otp_code_acc-1')))
          .data!;
      expect(rolledOverCode, isNot(initialCode));

      // 6. Backgrounding via resumed -> inactive -> hidden -> paused auto-locks immediately.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(bridge.isUnlocked, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // Rust vault memory is zeroized immediately while backgrounded.
      expect(bridge.isUnlocked, isFalse);
      expect(bridge.lockCallCount, 2);

      // Returning to foreground re-enables Flutter frame scheduling and renders /lock.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
    },
  );
}
