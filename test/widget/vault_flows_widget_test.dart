// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/app/sahayak_app.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_vault_bridge_client.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    required FakeVaultBridgeClient bridge,
    required FakeAndroidSecurityChannel security,
    double textScale = 1.0,
    Map<String, Object> initialPrefs = const {},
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
          unixClockProvider.overrideWithValue(() => 1765000000),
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
    'Add Account modal validates Base32 live and saves manual account',
    (tester) async {
      final bridge = FakeVaultBridgeClient(exists: true, isUnlocked: true);
      final security = FakeAndroidSecurityChannel();

      await pumpApp(tester, bridge: bridge, security: security);

      await tester.tap(find.byKey(const Key('home_add_account_fab')));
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
}
