// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/app/sahayak_app.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/account_editor/presentation/widgets/qr_camera_scanner_view.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/diagnostic_info.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:sahayak/main.dart';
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
    FakeQrImageDecoder? qrDecoder,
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
        key: UniqueKey(),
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
          qrImageDecoderProvider.overrideWithValue(
            qrDecoder ?? FakeQrImageDecoder(),
          ),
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

      // Privacy mask hides codes initially respecting digit count (6 vs 8) and
      // never leaks raw OTP digits into the accessibility tree.
      final semanticsHandle = tester.ensureSemantics();
      try {
        expect(find.text('••• •••'), findsOneWidget);
        expect(find.text('•••• ••••'), findsOneWidget);
        expect(find.text('482 910'), findsNothing);
        expect(find.text('4829 1034'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('482')), findsNothing);
        expect(
          find.bySemanticsLabel('Verification code hidden. Tap to reveal.'),
          findsAtLeastNWidgets(1),
        );
      } finally {
        semanticsHandle.dispose();
      }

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

      // 2. Tap manual Lock button in AppBar -> routes immediately to LockScreen and clears clipboard.
      await tester.tap(find.byKey(const Key('home_lock_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
      expect(find.text('Unlock your vault first.'), findsNothing);
      expect(security.clearClipboardCallCount, 1);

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

      // 6. Backgrounding via resumed -> inactive -> hidden -> paused auto-locks immediately
      // without clobbering the user's 30-second copied OTP clipboard window.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(bridge.isUnlocked, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // Rust vault memory is zeroized immediately while backgrounded.
      expect(bridge.isUnlocked, isFalse);
      expect(bridge.lockCallCount, 2);
      expect(security.clearClipboardCallCount, 1);

      // Returning to foreground re-enables Flutter frame scheduling and renders /lock.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
    },
  );

  testWidgets(
    'Categorized Settings live-updates AMOLED theme, bottom search bar, continuous digits, Z-A sort, and Hide Codes 5s auto-rehide',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-alpha',
            issuer: 'AlphaCloud',
            accountName: 'zulu@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
          AccountSummary(
            id: 'acc-zeta',
            issuer: 'ZetaMail',
            accountName: 'alice@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
        initialLiveOtps: const {
          'acc-alpha': LiveOtp(
            accountId: 'acc-alpha',
            formattedCode: '111 222',
            rawCode: '111222',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
          'acc-zeta': LiveOtp(
            accountId: 'acc-zeta',
            formattedCode: '999 888',
            rawCode: '999888',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
        },
      );
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      // Default top search bar sits above cards and A-Z issuer order places AlphaCloud above ZetaMail.
      expect(
        find.byKey(const Key('home_top_search_container')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home_bottom_search_dock')), findsNothing);
      final topSearchDy = tester
          .getTopLeft(find.byKey(const Key('home_top_search_container')))
          .dy;
      final alphaInitialDy = tester
          .getTopLeft(find.byKey(const Key('account_card_acc-alpha')))
          .dy;
      final zetaInitialDy = tester
          .getTopLeft(find.byKey(const Key('account_card_acc-zeta')))
          .dy;
      expect(topSearchDy, lessThan(alphaInitialDy));
      expect(alphaInitialDy, lessThan(zetaInitialDy));

      // Navigate to Settings tab via explicit NavigationDestination key.
      await tester.tap(find.byKey(const Key('nav_settings_destination')));
      await tester.pumpAndSettle();

      Future<void> ensureAndTap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      // Verify Security and Appearance headers, and enable Hide Codes.
      expect(find.text('Security'), findsOneWidget);
      await ensureAndTap(find.byKey(const Key('settings_hide_codes_switch')));

      await tester.ensureVisible(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);

      // Configure AMOLED theme, Bottom search bar, Continuous digits, Issuer (Z-A), and disable code animation.
      await ensureAndTap(find.byKey(const Key('settings_theme_amoled')));
      await ensureAndTap(find.text('Bottom'));
      await ensureAndTap(
        find.byKey(const Key('settings_digit_style_continuous')),
      );

      await ensureAndTap(find.byKey(const Key('settings_sort_order_dropdown')));
      await tester.tap(find.text('Issuer (Z–A)').last);
      await tester.pumpAndSettle();

      await ensureAndTap(find.byKey(const Key('settings_animate_code_switch')));

      // Switch back to Vault Home and verify every setting took live effect.
      await tester.tap(find.byKey(const Key('nav_vault_destination')));
      await tester.pumpAndSettle();

      // AMOLED Black theme uses true-black (#000000) surface.
      final vaultTheme = Theme.of(
        tester.element(find.byKey(const Key('home_bottom_search_dock'))),
      );
      expect(vaultTheme.colorScheme.surface, Colors.black);

      // Bottom search dock renders below account cards.
      expect(find.byKey(const Key('home_bottom_search_dock')), findsOneWidget);
      expect(find.byKey(const Key('home_top_search_container')), findsNothing);
      final bottomSearchDy = tester
          .getTopLeft(find.byKey(const Key('home_bottom_search_dock')))
          .dy;
      final zetaSortedDy = tester
          .getTopLeft(find.byKey(const Key('account_card_acc-zeta')))
          .dy;
      final alphaSortedDy = tester
          .getTopLeft(find.byKey(const Key('account_card_acc-alpha')))
          .dy;
      expect(zetaSortedDy, lessThan(alphaSortedDy));
      expect(bottomSearchDy, greaterThan(alphaSortedDy));

      // Hide Codes + Continuous digit style masks as 6 continuous dots with zero semantics leakage.
      final semanticsHandle = tester.ensureSemantics();
      try {
        expect(find.text('••••••'), findsNWidgets(2));
        expect(find.bySemanticsLabel(RegExp('999888|111222')), findsNothing);
        expect(
          find.bySemanticsLabel('Verification code hidden. Tap to reveal.'),
          findsAtLeastNWidgets(1),
        );
      } finally {
        semanticsHandle.dispose();
      }

      // Tap to reveal shows continuous digits ('999888').
      await tester.tap(find.byKey(const Key('account_card_acc-zeta')));
      await tester.pump();
      expect(find.text('999888'), findsOneWidget);

      // After 5 seconds, revealed code automatically re-hides.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('999888'), findsNothing);
      expect(find.text('••••••'), findsNWidgets(2));
    },
  );

  testWidgets(
    'Settings Support and Share open offline How to Use guide, copy zero-secret diagnostics, and dispatch HTTPS/share intents',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-secret',
            issuer: 'PrivateBank',
            accountName: 'vault-owner@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: ['Finance'],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
        initialLiveOtps: const {
          'acc-secret': LiveOtp(
            accountId: 'acc-secret',
            formattedCode: '731 942',
            rawCode: '731942',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
        },
      );
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('nav_settings_destination')));
      await tester.pumpAndSettle();

      Future<void> ensureAndTap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      // Verify Manage Your Data and Support section headers.
      await tester.ensureVisible(find.text('Manage Your Data'));
      await tester.pumpAndSettle();
      expect(find.text('Manage Your Data'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('settings_how_to_use_tile')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Support'), findsOneWidget);

      // Open offline How to Use guide screen.
      await ensureAndTap(find.byKey(const Key('settings_how_to_use_tile')));
      expect(find.byKey(const Key('how_to_use_screen')), findsOneWidget);
      expect(find.text('1. Adding accounts'), findsOneWidget);
      expect(find.text('2. Tap-to-copy & Hide codes'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // Copy Diagnostic Info must NEVER include vault accounts, issuers, or OTPs.
      await ensureAndTap(
        find.byKey(const Key('settings_copy_diagnostics_tile')),
      );

      final copied = security.lastCopiedPlainText;
      expect(copied, isNotNull);
      expect(copied, contains('App Version: $sahayakAppVersion'));
      expect(copied, contains('Android SDK: API 34'));
      expect(copied, contains('Primary ABI: arm64-v8a'));
      expect(copied, isNot(contains('PrivateBank')));
      expect(copied, isNot(contains('vault-owner@example.org')));
      expect(copied, isNot(contains('731942')));
      expect(copied, isNot(contains('731 942')));
      expect(
        find.text(
          'Diagnostic info copied (no vault data or secrets included).',
        ),
        findsOneWidget,
      );

      // Dismiss diagnostic snackbar before interacting with lower Settings tiles.
      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('settings_list_view'))),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      // Feedback opens GitHub Issues.
      await ensureAndTap(find.byKey(const Key('settings_feedback_tile')));
      expect(
        security.lastOpenedUrl,
        'https://github.com/BitDevCode/Sahayak-Authenticator/issues',
      );

      // Share section: Invite a friend + Rate / star Sahayak.
      await tester.ensureVisible(find.text('Share'));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsOneWidget);

      await ensureAndTap(find.byKey(const Key('settings_invite_friend_tile')));
      expect(
        security.lastSharedText,
        contains('https://github.com/BitDevCode/Sahayak-Authenticator'),
      );

      await ensureAndTap(find.byKey(const Key('settings_rate_star_tile')));
      expect(
        security.lastOpenedUrl,
        'https://github.com/BitDevCode/Sahayak-Authenticator',
      );
    },
  );

  testWidgets(
    'Auto-lock timeout of 30 seconds uses monotonic elapsedRealtime and resists wall-clock rollback',
    (tester) async {
      var nowUnixS = 1765000000;
      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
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
            tags: [],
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
        initialPrefs: const {'sahayak_pref_auto_lock_option': 'thirtySeconds'},
        clock: () => nowUnixS,
      );

      expect(find.text('GitHub'), findsOneWidget);

      // Background for 10 monotonic seconds (< 30s timeout): vault remains unlocked on resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(bridge.isUnlocked, isTrue);

      security.elapsedRealtimeMs += 10000;
      nowUnixS += 10;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(bridge.isUnlocked, isTrue);
      expect(find.text('GitHub'), findsOneWidget);

      // Background for 35 monotonic seconds while rolling wall clock backwards by 10 minutes:
      // monotonic elapsedRealtime still triggers auto-lock on resume without clearing clipboard.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      security.elapsedRealtimeMs += 35000;
      nowUnixS -= 600;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(bridge.isUnlocked, isFalse);
      expect(security.clearClipboardCallCount, 0);
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
    },
  );

  testWidgets(
    'Unrelated preference toggle does not reset the foreground inactivity timer',
    (tester) async {
      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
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
            tags: [],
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
        initialPrefs: const {'sahayak_pref_auto_lock_option': 'thirtySeconds'},
      );

      expect(find.text('GitHub'), findsOneWidget);

      // Advance 20 seconds (< 30s inactivity timeout): still unlocked.
      await tester.pump(const Duration(seconds: 20));
      expect(bridge.isUnlocked, isTrue);

      // Toggle an unrelated preference (animateCodeChange); must NOT reset the 30s timer.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SahayakApp)),
      );
      await container
          .read(appPreferencesProvider.notifier)
          .setAnimateCodeChange(enabled: false);
      await tester.pump();

      // Advance 11 more seconds (31s total since start, only 11s since toggle): must lock.
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(bridge.isUnlocked, isFalse);
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
    },
  );

  testWidgets(
    'Photo Picker stays unlocked under immediate auto-lock when returning within 2 minutes and zeroes QR buffer',
    (tester) async {
      final qrBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]);
      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel();
      final decoder = FakeQrImageDecoder(
        decodedText: 'otpauth://totp/GitHub:bitdevcode?secret=JBSWY3DPEHPK3PXP',
      );

      security.onPickQrImage = () async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        security.elapsedRealtimeMs += 4000;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        return qrBytes;
      };

      await pumpApp(
        tester,
        bridge: bridge,
        security: security,
        qrDecoder: decoder,
      );

      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('scanner_qr_image_button')));
      await tester.pumpAndSettle();

      expect(bridge.isUnlocked, isTrue);
      expect(find.byKey(const Key('lock_password_field')), findsNothing);
      expect(
        find.byKey(const Key('editor_confirm_scanned_button')),
        findsOneWidget,
      );
      expect(qrBytes.every((b) => b == 0), isTrue);
    },
  );

  testWidgets(
    'SAF backup import stays unlocked under immediate auto-lock within 2 minutes and locks if abandoned past 2 minutes',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel();

      security.onImportBackupViaSaf = () async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        security.elapsedRealtimeMs += 5000;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        return Uint8List.fromList([1, 2, 3, 4]);
      };

      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('nav_settings_destination')));
      await tester.pumpAndSettle();

      final importTile = find.byKey(const Key('settings_import_backup_tile'));
      await tester.ensureVisible(importTile);
      await tester.pumpAndSettle();
      await tester.tap(importTile);
      await tester.pumpAndSettle();

      // Vault stayed unlocked and rendered the backup password dialog.
      expect(bridge.isUnlocked, isTrue);
      expect(
        find.byKey(const Key('restore_backup_password_field')),
        findsOneWidget,
      );

      // Dismiss the dialog and simulate an abandoned SAF picker (> 2 minutes elapsed).
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      security.onImportBackupViaSaf = () async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        security.elapsedRealtimeMs += 130000;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        return null;
      };

      await tester.ensureVisible(importTile);
      await tester.pumpAndSettle();
      await tester.tap(importTile);
      await tester.pumpAndSettle();

      expect(bridge.isUnlocked, isFalse);
      expect(find.byKey(const Key('lock_password_field')), findsOneWidget);
    },
  );

  testWidgets(
    'Secret inputs disable IME personalized learning, autocorrect, and suggestions',
    (tester) async {
      void expectHardenedSecretField(Key fieldKey) {
        final editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(fieldKey),
            matching: find.byType(EditableText),
          ),
        );
        expect(editable.enableIMEPersonalizedLearning, isFalse);
        expect(editable.autocorrect, isFalse);
        expect(editable.enableSuggestions, isFalse);
      }

      // 1. Vault Setup master & confirm password fields.
      final setupBridge = FakeVaultBridgeClient();
      final setupSecurity = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: setupBridge, security: setupSecurity);
      expectHardenedSecretField(const Key('setup_master_password_field'));
      expectHardenedSecretField(const Key('setup_confirm_password_field'));

      // 2. Lock Screen password field.
      final lockBridge = FakeVaultBridgeClient(exists: true);
      final lockSecurity = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: lockBridge, security: lockSecurity);
      expectHardenedSecretField(const Key('lock_password_field'));

      // 3. Manual account Base32 secret field.
      final editorBridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
      );
      final editorSecurity = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: editorBridge, security: editorSecurity);
      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();
      expectHardenedSecretField(const Key('editor_secret_field'));
    },
  );

  testWidgets(
    'UI polish renders deterministic avatars, <=5s expiring state, compact FAB when non-empty, lock trust footer, and tap-only Base32 paste normalization',
    (tester) async {
      // 1. Lock Screen shows offline trust footer and biometrics-first FilledButton.
      final lockBridge = FakeVaultBridgeClient(
        exists: true,
        biometricSlotPresent: true,
      );
      final lockSecurity = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: lockBridge, security: lockSecurity);
      expect(find.text('Offline vault · Zero network'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(
          find.byKey(const Key('lock_biometric_button')),
        ),
        isA<FilledButton>(),
      );
      expect(
        tester.widget<FilledButton>(
          find.byKey(const Key('lock_unlock_button')),
        ),
        isA<FilledButton>(),
      );

      // 2. Empty Vault Home uses extended FAB; populated Vault Home collapses FAB,
      // renders deterministic distinct issuer avatar colors, masked pill, and 5s expiring state.
      final emptyBridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      await pumpApp(tester, bridge: emptyBridge, security: lockSecurity);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_add_account_fab')),
          matching: find.text('Add account'),
        ),
        findsOneWidget,
      );

      final homeBridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-gh',
            issuer: 'GitHub',
            accountName: 'dev@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
          AccountSummary(
            id: 'acc-pm',
            issuer: 'Proton',
            accountName: 'mail@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
        initialLiveOtps: const {
          'acc-gh': LiveOtp(
            accountId: 'acc-gh',
            formattedCode: '482 910',
            rawCode: '482910',
            periodSeconds: 30,
            remainingSeconds: 5,
            progress: 5 / 30,
            isExpiringSoon: false,
          ),
          'acc-pm': LiveOtp(
            accountId: 'acc-pm',
            formattedCode: '123 456',
            rawCode: '123456',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
        },
      );
      await pumpApp(
        tester,
        bridge: homeBridge,
        security: lockSecurity,
        initialPrefs: const {'sahayak_pref_privacy_mask': true},
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('home_add_account_fab')),
          matching: find.text('Add account'),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('otp_masked_pill_acc-gh')), findsOneWidget);
      expect(
        tester
            .widget<OtpCountdownRing>(
              find.byKey(const Key('countdown_ring_acc-gh')),
            )
            .isExpiringSoon,
        isTrue,
      );

      final ghBadge = tester.widget<DecoratedBox>(
        find.byKey(const Key('account_monogram_acc-gh')),
      );
      final pmBadge = tester.widget<DecoratedBox>(
        find.byKey(const Key('account_monogram_acc-pm')),
      );
      expect(
        (ghBadge.decoration as BoxDecoration).color,
        isNot(equals((pmBadge.decoration as BoxDecoration).color)),
      );

      // 3. Tap-only Paste button strips spaces/hyphens and uppercases Base32 input.
      String? clipboardText;
      var clipboardGetCount = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments;
          if (args is Map<Object?, Object?>) {
            final raw = args['text'];
            if (raw is String) {
              clipboardText = raw;
            }
          }
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          clipboardGetCount += 1;
          return clipboardText == null
              ? null
              : <String, Object?>{'text': clipboardText};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await Clipboard.setData(const ClipboardData(text: 'jbsw y3dp-ehpk 3pxp'));
      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();

      // Secret field remains empty and clipboard is untouched until Paste is tapped.
      expect(clipboardGetCount, 0);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('editor_secret_field')))
            .controller!
            .text,
        isEmpty,
      );

      await tester.tap(find.byKey(const Key('editor_paste_secret_button')));
      await tester.pumpAndSettle();
      expect(clipboardGetCount, 1);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('editor_secret_field')))
            .controller!
            .text,
        'JBSWY3DPEHPK3PXP',
      );
      expect(find.text('Valid Base32 secret'), findsOneWidget);
    },
  );

  testWidgets(
    'Pass 3 renders curated brand avatars, inline Copied pill morph with 1500ms revert, and tappable Privacy & Audit sheet',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-gh',
            issuer: 'GitHub',
            accountName: 'dev@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
          AccountSummary(
            id: 'acc-gl',
            issuer: 'GitLab',
            accountName: 'ops@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
          AccountSummary(
            id: 'acc-un',
            issuer: 'Unknown Service',
            accountName: 'user@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
        initialLiveOtps: const {
          'acc-gh': LiveOtp(
            accountId: 'acc-gh',
            formattedCode: '482 910',
            rawCode: '482910',
            periodSeconds: 30,
            remainingSeconds: 20,
            progress: 20 / 30,
            isExpiringSoon: false,
          ),
          'acc-gl': LiveOtp(
            accountId: 'acc-gl',
            formattedCode: '654 321',
            rawCode: '654321',
            periodSeconds: 30,
            remainingSeconds: 22,
            progress: 22 / 30,
            isExpiringSoon: false,
          ),
          'acc-un': LiveOtp(
            accountId: 'acc-un',
            formattedCode: '111 222',
            rawCode: '111222',
            periodSeconds: 30,
            remainingSeconds: 24,
            progress: 24 / 30,
            isExpiringSoon: false,
          ),
        },
      );
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      // Curated brand monograms + fallback monogram.
      expect(
        find.descendant(
          of: find.byKey(const Key('account_monogram_acc-gh')),
          matching: find.text('GH'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_monogram_acc-gl')),
          matching: find.text('GL'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_monogram_acc-un')),
          matching: find.text('US'),
        ),
        findsOneWidget,
      );

      // Tap card to copy -> morphs trailing action into Copied pill, then reverts after 1500ms.
      await tester.tap(find.byKey(const Key('account_card_acc-gh')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(security.lastCopiedCode, '482910');
      expect(
        find.byKey(const Key('account_copied_pill_acc-gh')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_copied_pill_acc-gh')),
          matching: find.text('Copied'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account_action_button_acc-gh')),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byKey(const Key('account_copied_pill_acc-gh')), findsNothing);
      expect(
        find.byKey(const Key('account_action_button_acc-gh')),
        findsOneWidget,
      );

      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('nav_settings_destination'))),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Navigate to Settings and tap Privacy & Audit card to open detail sheet.
      await tester.tap(find.byKey(const Key('nav_settings_destination')));
      await tester.pumpAndSettle();

      final auditTile = find.byKey(const Key('settings_privacy_audit_tile'));
      await tester.ensureVisible(auditTile);
      await tester.pumpAndSettle();

      await tester.tap(auditTile);
      await tester.pumpAndSettle();

      expect(find.text('Cryptography & Privacy Audit'), findsOneWidget);
      expect(find.text('Argon2id key derivation'), findsOneWidget);
      expect(find.text('XChaCha20-Poly1305 AEAD'), findsOneWidget);
      expect(find.text('Android Keystore biometrics'), findsOneWidget);
      expect(find.text('Zero INTERNET permission'), findsOneWidget);
      expect(find.text('Open-source GPL-3.0'), findsOneWidget);

      final closeButton = find.byKey(const Key('settings_audit_close_button'));
      await tester.ensureVisible(closeButton);
      await tester.pumpAndSettle();
      await tester.tap(closeButton);
      await tester.pumpAndSettle();
      expect(find.text('Cryptography & Privacy Audit'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'VaultHomeScreen shows localized error snackbars on copy, pin, HOTP, and delete failures without false success feedback',
    (tester) async {
      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-hotp',
            issuer: 'Yubico',
            accountName: 'admin',
            otpType: VaultOtpType.hotp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 3,
            tags: [],
            pinned: false,
            updatedAt: 1765000000,
          ),
        ],
      );
      final security = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: bridge, security: security);

      // Copy failure must not show Copied pill or copy success snackbar.
      security.nextCopySensitiveOtpError = StateError('clipboard unavailable');
      await tester.tap(find.byKey(const Key('account_card_acc-hotp')));
      await tester.pumpAndSettle();
      expect(
        find.text('An unexpected vault error occurred. Please try again.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account_copied_pill_acc-hotp')),
        findsNothing,
      );
      expect(
        find.text('Code copied. Clipboard auto-clears in 30 seconds.'),
        findsNothing,
      );
      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('account_card_acc-hotp'))),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // HOTP failure must not show HOTP advanced snackbar.
      bridge.nextIncrementHotpError = const AccountNotFoundFailure();
      await tester.tap(find.byKey(const Key('hotp_next_button_acc-hotp')));
      await tester.pumpAndSettle();
      expect(find.text('That account could not be found.'), findsOneWidget);
      expect(find.text('Generated next HOTP code.'), findsNothing);
      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('account_card_acc-hotp'))),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Pin failure from bottom sheet shows error snackbar.
      bridge.nextUpdateMetadataError = StateError('io failed');
      await tester.longPress(find.byKey(const Key('account_card_acc-hotp')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin to top'));
      await tester.pumpAndSettle();
      expect(
        find.text('An unexpected vault error occurred. Please try again.'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('account_card_acc-hotp'))),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Delete failure shows error snackbar and suppresses deleted snackbar.
      bridge.nextSoftDeleteError = StateError('delete failed');
      await tester.longPress(find.byKey(const Key('account_card_acc-hotp')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(
        find.text('An unexpected vault error occurred. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Account removed from vault.'), findsNothing);
    },
  );

  testWidgets(
    'AccountEditorSheet clears secret before saveManual, focuses secret field, and explains secret was cleared on failure',
    (tester) async {
      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel();
      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('editor_issuer_field')),
        'GitHub',
      );
      await tester.enterText(
        find.byKey(const Key('editor_account_name_field')),
        'dev@example.org',
      );
      await tester.enterText(
        find.byKey(const Key('editor_secret_field')),
        'JBSWY3DPEHPK3PXP',
      );
      await tester.pump();

      bridge.nextAddManualError = StateError('write failed');
      await tester.tap(find.byKey(const Key('editor_save_button')));
      await tester.pumpAndSettle();

      final secretField = tester.widget<TextFormField>(
        find.byKey(const Key('editor_secret_field')),
      );
      expect(secretField.controller!.text, isEmpty);
      expect(
        find.byKey(const Key('editor_secret_cleared_notice')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('editor_secret_field')),
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
    },
  );

  testWidgets(
    '30s auto-lock timer resets on typing in unlocked screens, sheets, and dialogs, ignores programmatic clears and clock ticks, and locks on idle',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-1',
            issuer: 'GitHub',
            accountName: 'dev@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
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
        initialPrefs: const {'sahayak_pref_auto_lock_option': 'thirtySeconds'},
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SahayakApp)),
      );

      // Wait 20s (clock ticks every 1s must not extend timeout), then type in search.
      await tester.pump(const Duration(seconds: 20));
      expect(container.read(vaultSessionProvider).value?.isUnlocked, isTrue);

      await tester.enterText(find.byKey(const Key('home_search_field')), 'Git');
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      // 40s total since start, but only 20s since typing -> still unlocked.
      expect(container.read(vaultSessionProvider).value?.isUnlocked, isTrue);

      // Programmatic controller clear must NOT reset inactivity timer.
      final searchField = tester.widget<TextField>(
        find.byKey(const Key('home_search_field')),
      );
      searchField.controller!.clear();
      await tester.pump();

      // Open AccountEditorSheet and type via onChanged after 20s -> resets timer.
      await tester.tap(find.byKey(const Key('home_add_account_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanner_enter_manual_button')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 20));
      await tester.enterText(
        find.byKey(const Key('editor_issuer_field')),
        'Proton',
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(container.read(vaultSessionProvider).value?.isUnlocked, isTrue);

      // Close sheet, navigate to Settings -> Change password dialog and type.
      Navigator.of(
        tester.element(find.byKey(const Key('editor_issuer_field'))),
      ).pop();
      await tester.pumpAndSettle();
      Navigator.of(
        tester.element(find.byKey(const Key('scanner_enter_manual_button'))),
      ).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_settings_destination')));
      await tester.pumpAndSettle();
      final changePwTile = find.text('Change master password');
      await tester.ensureVisible(changePwTile);
      await tester.pumpAndSettle();
      await tester.tap(changePwTile);
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 20));
      await tester.enterText(
        find.byKey(const Key('change_pw_current_field')),
        'abc',
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(container.read(vaultSessionProvider).value?.isUnlocked, isTrue);

      // Programmatic controller clear must NOT reset the inactivity timer.
      final pwField = tester.widget<TextFormField>(
        find.byKey(const Key('change_pw_current_field')),
      );
      pwField.controller!.clear();
      await tester.pump();

      // Remaining 11s finishes the 30s idle window from the last user keystroke.
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(container.read(vaultSessionProvider).value?.isUnlocked, isFalse);
    },
  );

  testWidgets(
    'SahayakBootstrap shows localized StartupErrorApp on startup failure and recovers on Retry',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var failOnce = true;

      await tester.pumpWidget(
        SahayakBootstrap(
          securityChannel: FakeAndroidSecurityChannel(),
          initializeDependencies: () async {
            if (failOnce) {
              failOnce = false;
              throw StateError('bridge init failed');
            }
            return (
              prefs: prefs,
              vaultPaths: const VaultPaths(
                vaultFilePath: '/tmp/boot_vault.sahayak',
                backoffStatePath: '/tmp/boot_backoff.json',
              ),
            );
          },
          appBuilder: (_, _) => const MaterialApp(
            home: Scaffold(body: Text('Bootstrapped Ready')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unable to start Sahayak'), findsOneWidget);
      expect(find.byKey(const Key('startup_retry_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('startup_retry_button')));
      await tester.pumpAndSettle();
      expect(find.text('Bootstrapped Ready'), findsOneWidget);
    },
  );

  testWidgets(
    'Multi-column VaultHome cards render compact and comfortable densities with tags and HOTP at widths 600 and 840 and 1.0x/2.0x text scale without overflow',
    (tester) async {
      addTearDown(tester.view.reset);

      const accounts = [
        AccountSummary(
          id: 'acc-hotp',
          issuer: 'Hardware Security Key',
          accountName: 'admin-recovery@example.org',
          otpType: VaultOtpType.hotp,
          algorithm: VaultHashAlgorithm.sha1,
          digits: 6,
          period: 30,
          counter: 42,
          tags: ['Hardware', 'Finance', 'Recovery', 'Work'],
          pinned: true,
          updatedAt: 1765000000,
        ),
        AccountSummary(
          id: 'acc-totp',
          issuer: 'GitHub Enterprise',
          accountName: 'bitdevcode@example.org',
          otpType: VaultOtpType.totp,
          algorithm: VaultHashAlgorithm.sha256,
          digits: 8,
          period: 30,
          counter: 0,
          tags: ['Work', 'Engineering', 'Production'],
          pinned: false,
          updatedAt: 1765000000,
        ),
      ];

      for (final width in [600.0, 840.0]) {
        for (final textScale in [1.0, 2.0]) {
          for (final densityIndex in [0, 1]) {
            tester.view.physicalSize = Size(width, 1000);
            tester.view.devicePixelRatio = 1.0;

            final bridge = FakeVaultBridgeClient(
              exists: true,
              isUnlocked: true,
              initialAccounts: accounts,
            );
            final security = FakeAndroidSecurityChannel();

            await pumpApp(
              tester,
              bridge: bridge,
              security: security,
              textScale: textScale,
              initialPrefs: {'sahayak_pref_card_density': densityIndex},
            );

            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Unexpected layout/overflow exception at width=$width, '
                  'textScale=$textScale, densityIndex=$densityIndex',
            );
            expect(find.text('HOTP · Counter 42'), findsOneWidget);
            expect(find.text('Recovery'), findsOneWidget);
          }
        }
      }
    },
  );

  testWidgets(
    'AccountOtpCard honors MediaQuery.disableAnimations for copied pill and code-change animations',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      var nowUnixS = 1765000029;
      final bridge = FakeVaultBridgeClient(
        exists: true,
        isUnlocked: true,
        dynamicTotpCodes: true,
        initialAccounts: const [
          AccountSummary(
            id: 'acc-1',
            issuer: 'GitHub',
            accountName: 'dev@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: [],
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

      // Copied pill renders directly without AnimatedSwitcher / FadeTransition when disableAnimations is true.
      await tester.tap(find.byKey(const Key('account_card_acc-1')));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('account_card_acc-1')),
          matching: find.byType(AnimatedSwitcher),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_card_acc-1')),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('account_copied_pill_acc-1')),
        findsOneWidget,
      );

      // Roll over TOTP period: code updates without FadeTransition/SlideTransition.
      nowUnixS = 1765000030;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('account_card_acc-1')),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('account_card_acc-1')),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
    },
  );
}
