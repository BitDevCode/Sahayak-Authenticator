import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';

final vaultHomeRepositoryProvider = Provider<VaultHomeRepository>(
  (ref) => VaultHomeRepository(
    bridge: ref.watch(vaultBridgeClientProvider),
    security: ref.watch(androidSecurityChannelProvider),
    paths: ref.watch(vaultPathsProvider),
    clock: ref.watch(unixClockProvider),
  ),
);

/// Data source for unlocked vault accounts and live OTP computation.
final class VaultHomeRepository {
  const VaultHomeRepository({
    required this.bridge,
    required this.security,
    required this.paths,
    required this.clock,
  });

  final VaultBridgeClient bridge;
  final AndroidSecurityChannel security;
  final VaultPaths paths;
  final UnixClock clock;

  Future<VaultHomeState> loadAccountsAndLiveOtps() async {
    final nowUnixS = clock();
    final accounts = await bridge.listAccounts();
    final liveOtps = await bridge.computeLiveOtps(nowUnixS: nowUnixS);
    return _combine(
      accounts: accounts,
      liveOtps: liveOtps,
      syncedAtUnixS: nowUnixS,
    );
  }

  /// Recomputes live OTP codes from Rust without reloading account metadata.
  Future<VaultHomeState> refreshLiveOtpsOnly(VaultHomeState current) async {
    final nowUnixS = clock();
    final liveOtps = await bridge.computeLiveOtps(nowUnixS: nowUnixS);
    final accounts = current.items
        .map((item) => item.account)
        .toList(growable: false);
    return _combine(
      accounts: accounts,
      liveOtps: liveOtps,
      syncedAtUnixS: nowUnixS,
    );
  }

  VaultHomeState _combine({
    required List<AccountSummary> accounts,
    required List<LiveOtp> liveOtps,
    required int syncedAtUnixS,
  }) {
    final otpById = <String, LiveOtp>{
      for (final otp in liveOtps) otp.accountId: otp,
    };

    final items = <AccountOtpView>[];
    final tagSet = <String>{};
    for (final account in accounts) {
      tagSet.addAll(account.tags);
      final otp = otpById[account.id];
      if (otp != null) {
        items.add(AccountOtpView(account: account, liveOtp: otp));
      }
    }

    final sortedTags = tagSet.toList()..sort();
    return VaultHomeState(
      items: items,
      availableTags: sortedTags,
      syncedAtUnixS: syncedAtUnixS,
    );
  }

  Future<void> copySensitiveOtp({
    required String rawCode,
    required String label,
  }) => security.copySensitiveOtp(code: rawCode, label: label);

  Future<AccountSummary> togglePin(AccountSummary account) =>
      bridge.updateAccountMetadata(
        vaultPath: paths.vaultFilePath,
        input: AccountMetadataUpdate(
          id: account.id,
          issuer: account.issuer,
          accountName: account.accountName,
          tags: account.tags,
          pinned: !account.pinned,
        ),
        nowUnixS: clock(),
      );

  Future<LiveOtp> incrementHotp(String accountId) =>
      bridge.incrementHotpCounter(
        vaultPath: paths.vaultFilePath,
        accountId: accountId,
        nowUnixS: clock(),
      );

  Future<void> softDelete(String accountId) => bridge.softDeleteAccount(
    vaultPath: paths.vaultFilePath,
    accountId: accountId,
    nowUnixS: clock(),
  );
}
