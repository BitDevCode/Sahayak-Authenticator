import 'package:flutter/foundation.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';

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
      isExpiringSoon:
          liveOtp.isExpiringSoon ||
          (liveOtp.remainingSeconds > 0 && liveOtp.remainingSeconds <= 5),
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
    isExpiringSoon: clampedRemaining <= 5,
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

/// Formats raw OTP digits according to the user's selected [digitStyle].
String formatOtpCode(String rawCode, {required OtpDigitStyle digitStyle}) {
  final trimmed = rawCode.replaceAll(' ', '');
  return switch (digitStyle) {
    OtpDigitStyle.grouped => formatGroupedOtpCode(trimmed),
    OtpDigitStyle.continuous => trimmed,
  };
}

/// Formats a privacy-masked placeholder matching [digits] and [digitStyle]
/// without ever referencing the actual OTP digits.
String formatMaskedOtpCode({
  required int digits,
  required OtpDigitStyle digitStyle,
}) {
  const dot = '\u2022';
  final count = digits > 0 ? digits : 6;
  if (digitStyle == OtpDigitStyle.continuous) {
    return dot * count;
  }
  if (count == 6) {
    return '${dot * 3} ${dot * 3}';
  }
  if (count == 8) {
    return '${dot * 4} ${dot * 4}';
  }
  if (count == 7) {
    return '${dot * 3} ${dot * 4}';
  }
  return dot * count;
}

/// Derives a crisp 1–2 character uppercase monogram for an account avatar badge.
String issuerMonogram(String issuer, String accountName) {
  final source = issuer.trim().isNotEmpty ? issuer.trim() : accountName.trim();
  if (source.isEmpty) {
    return '?';
  }
  final tokens = source
      .split(RegExp(r'[\s._\-+@:/]+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  if (tokens.length >= 2) {
    final first = String.fromCharCode(tokens[0].runes.first);
    final second = String.fromCharCode(tokens[1].runes.first);
    return '$first$second'.toUpperCase();
  }
  final runes = tokens.isNotEmpty ? tokens.first.runes : source.runes;
  final takeTwo = runes.take(2).map(String.fromCharCode).join();
  return takeTwo.toUpperCase();
}

/// Pure filtering and sorting: pinned accounts always remain first, followed by
/// deterministic case-insensitive ordering according to [sortOrder].
List<AccountOtpView> filterAndSortAccounts({
  required List<AccountOtpView> items,
  required String query,
  required String? selectedTag,
  AccountSortOrder sortOrder = AccountSortOrder.issuerAsc,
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
    final issuerA = a.account.issuer.toLowerCase();
    final issuerB = b.account.issuer.toLowerCase();
    final accountA = a.account.accountName.toLowerCase();
    final accountB = b.account.accountName.toLowerCase();

    final primaryCmp = switch (sortOrder) {
      AccountSortOrder.issuerAsc => issuerA.compareTo(issuerB),
      AccountSortOrder.issuerDesc => issuerB.compareTo(issuerA),
      AccountSortOrder.accountAsc => accountA.compareTo(accountB),
    };
    if (primaryCmp != 0) return primaryCmp;

    final secondaryCmp = switch (sortOrder) {
      AccountSortOrder.issuerAsc ||
      AccountSortOrder.issuerDesc => accountA.compareTo(accountB),
      AccountSortOrder.accountAsc => issuerA.compareTo(issuerB),
    };
    if (secondaryCmp != 0) return secondaryCmp;

    return a.account.id.compareTo(b.account.id);
  });

  return filtered;
}
