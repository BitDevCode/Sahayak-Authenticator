import 'package:flutter/foundation.dart';
import 'package:sahayak/core/ffi/vault_models.dart';

/// Combined view model pairing secret-free account metadata with its live OTP.
@immutable
final class AccountOtpView {
  const AccountOtpView({required this.account, required this.liveOtp});

  final AccountSummary account;
  final LiveOtp liveOtp;
}

/// Immutable state rendered by `VaultHomeScreen`.
@immutable
final class VaultHomeState {
  const VaultHomeState({
    required this.items,
    required this.availableTags,
    this.syncedAtUnixS = 0,
  });

  static const empty = VaultHomeState(items: [], availableTags: []);

  final List<AccountOtpView> items;
  final List<String> availableTags;

  /// Unix epoch seconds when [items] were computed by Rust.
  final int syncedAtUnixS;

  /// Returns `true` if any TOTP account has rolled past its period boundary
  /// relative to [syncedAtUnixS] (or if the wall clock moved backwards).
  bool needsOtpRolloverRefresh(int nowUnixS) {
    if (items.isEmpty) return false;
    if (nowUnixS < syncedAtUnixS) return true;
    final elapsedS = nowUnixS - syncedAtUnixS;
    if (elapsedS == 0) return false;

    for (final item in items) {
      if (item.account.otpType != VaultOtpType.totp) continue;
      final remainingAtSync = item.liveOtp.remainingSeconds;
      if (remainingAtSync <= 0 || elapsedS >= remainingAtSync) {
        return true;
      }
    }
    return false;
  }
}

/// Pure Dart TOTP countdown values derived without touching Rust FFI.
@immutable
final class TotpCountdownSnapshot {
  const TotpCountdownSnapshot({
    required this.remainingSeconds,
    required this.progress,
    required this.isExpiringSoon,
  });

  final int remainingSeconds;
  final double progress;
  final bool isExpiringSoon;
}

/// Computes the live TOTP countdown purely in Dart from the last Rust snapshot.
///
/// Preserves Rust's exact values when `nowUnixS == syncedAtUnixS` and smoothly
/// counts down inside the current period without invoking FFI.
TotpCountdownSnapshot computeTotpCountdown({
  required LiveOtp liveOtp,
  required int periodSeconds,
  required int syncedAtUnixS,
  required int nowUnixS,
}) {
  final period = periodSeconds > 0
      ? periodSeconds
      : (liveOtp.periodSeconds > 0 ? liveOtp.periodSeconds : 30);
  final deltaS = nowUnixS - syncedAtUnixS;

  if (deltaS == 0) {
    return TotpCountdownSnapshot(
      remainingSeconds: liveOtp.remainingSeconds,
      progress: liveOtp.progress.clamp(0.0, 1.0),
      isExpiringSoon: liveOtp.isExpiringSoon,
    );
  }

  final int remaining;
  if (deltaS > 0 && liveOtp.remainingSeconds > deltaS) {
    remaining = liveOtp.remainingSeconds - deltaS;
  } else {
    final elapsedInStep = ((nowUnixS % period) + period) % period;
    remaining = period - elapsedInStep;
  }

  final clampedRemaining = remaining.clamp(1, period);
  return TotpCountdownSnapshot(
    remainingSeconds: clampedRemaining,
    progress: (clampedRemaining / period).clamp(0.0, 1.0),
    isExpiringSoon: clampedRemaining < 5,
  );
}

/// Formats raw OTP digits into visually scannable groups (`482 910` or `4829 1034`).
String formatGroupedOtpCode(String rawCode) {
  final trimmed = rawCode.replaceAll(' ', '');
  if (trimmed.length == 6) {
    return '${trimmed.substring(0, 3)} ${trimmed.substring(3)}';
  }
  if (trimmed.length == 8) {
    return '${trimmed.substring(0, 4)} ${trimmed.substring(4)}';
  }
  if (trimmed.length == 7) {
    return '${trimmed.substring(0, 3)} ${trimmed.substring(3)}';
  }
  return trimmed;
}

/// Pure filtering and sorting: pinned accounts first, then alphabetical issuer/name.
List<AccountOtpView> filterAndSortAccounts({
  required List<AccountOtpView> items,
  required String query,
  required String? selectedTag,
}) {
  final normalizedQuery = query.trim().toLowerCase();
  final filtered = items.where((item) {
    final acc = item.account;
    if (selectedTag != null && !acc.tags.contains(selectedTag)) {
      return false;
    }
    if (normalizedQuery.isEmpty) {
      return true;
    }
    final inIssuer = acc.issuer.toLowerCase().contains(normalizedQuery);
    final inName = acc.accountName.toLowerCase().contains(normalizedQuery);
    final inTag = acc.tags.any(
      (tag) => tag.toLowerCase().contains(normalizedQuery),
    );
    return inIssuer || inName || inTag;
  }).toList();

  filtered.sort((a, b) {
    if (a.account.pinned != b.account.pinned) {
      return a.account.pinned ? -1 : 1;
    }
    final issuerCmp = a.account.issuer.toLowerCase().compareTo(
      b.account.issuer.toLowerCase(),
    );
    if (issuerCmp != 0) return issuerCmp;
    return a.account.accountName.toLowerCase().compareTo(
      b.account.accountName.toLowerCase(),
    );
  });

  return filtered;
}
