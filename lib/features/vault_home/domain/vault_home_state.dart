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

/// Visual avatar metadata resolved offline from an account's issuer.
@immutable
final class IssuerAvatarSpec {
  const IssuerAvatarSpec({
    required this.monogram,
    required this.lightBackgroundArgb,
    required this.lightForegroundArgb,
    required this.darkBackgroundArgb,
    required this.darkForegroundArgb,
    required this.isCuratedBrand,
  });

  final String monogram;
  final int lightBackgroundArgb;
  final int lightForegroundArgb;
  final int darkBackgroundArgb;
  final int darkForegroundArgb;
  final bool isCuratedBrand;
}

@immutable
final class _CuratedBrandSpec {
  const _CuratedBrandSpec({
    required this.aliases,
    required this.monogram,
    required this.lightBackgroundArgb,
    required this.lightForegroundArgb,
    required this.darkBackgroundArgb,
    required this.darkForegroundArgb,
  });

  final List<String> aliases;
  final String monogram;
  final int lightBackgroundArgb;
  final int lightForegroundArgb;
  final int darkBackgroundArgb;
  final int darkForegroundArgb;
}

const List<_CuratedBrandSpec> _curatedBrands = [
  _CuratedBrandSpec(
    aliases: ['github'],
    monogram: 'GH',
    lightBackgroundArgb: 0xFFE4E7EC,
    lightForegroundArgb: 0xFF1F2328,
    darkBackgroundArgb: 0xFF282E37,
    darkForegroundArgb: 0xFFE6EDF3,
  ),
  _CuratedBrandSpec(
    aliases: ['gitlab'],
    monogram: 'GL',
    lightBackgroundArgb: 0xFFFCE4D8,
    lightForegroundArgb: 0xFF7D2E0B,
    darkBackgroundArgb: 0xFF472415,
    darkForegroundArgb: 0xFFFFD8C4,
  ),
  _CuratedBrandSpec(
    aliases: ['google'],
    monogram: 'G',
    lightBackgroundArgb: 0xFFDCE8FF,
    lightForegroundArgb: 0xFF174EA6,
    darkBackgroundArgb: 0xFF1D3359,
    darkForegroundArgb: 0xFFD6E3FF,
  ),
  _CuratedBrandSpec(
    aliases: ['proton', 'protonmail'],
    monogram: 'PM',
    lightBackgroundArgb: 0xFFEBE4FF,
    lightForegroundArgb: 0xFF4A2B9C,
    darkBackgroundArgb: 0xFF2F2357,
    darkForegroundArgb: 0xFFE7DEFF,
  ),
  _CuratedBrandSpec(
    aliases: ['cloudflare'],
    monogram: 'CF',
    lightBackgroundArgb: 0xFFFFE6CC,
    lightForegroundArgb: 0xFF7A3800,
    darkBackgroundArgb: 0xFF4A2B11,
    darkForegroundArgb: 0xFFFFDFC2,
  ),
  _CuratedBrandSpec(
    aliases: ['aws', 'amazon'],
    monogram: 'AWS',
    lightBackgroundArgb: 0xFFFFE9CF,
    lightForegroundArgb: 0xFF6B3A00,
    darkBackgroundArgb: 0xFF422C13,
    darkForegroundArgb: 0xFFFFE2BD,
  ),
  _CuratedBrandSpec(
    aliases: ['microsoft', 'azure', 'outlook', 'office365'],
    monogram: 'MS',
    lightBackgroundArgb: 0xFFD8EDFF,
    lightForegroundArgb: 0xFF0B4F82,
    darkBackgroundArgb: 0xFF163552,
    darkForegroundArgb: 0xFFD1EAFF,
  ),
  _CuratedBrandSpec(
    aliases: ['discord'],
    monogram: 'DC',
    lightBackgroundArgb: 0xFFE0E3FF,
    lightForegroundArgb: 0xFF343C99,
    darkBackgroundArgb: 0xFF262C5E,
    darkForegroundArgb: 0xFFDDE0FF,
  ),
  _CuratedBrandSpec(
    aliases: ['bitwarden'],
    monogram: 'BW',
    lightBackgroundArgb: 0xFFDCEAFF,
    lightForegroundArgb: 0xFF114685,
    darkBackgroundArgb: 0xFF193254,
    darkForegroundArgb: 0xFFD4E6FF,
  ),
  _CuratedBrandSpec(
    aliases: ['steam'],
    monogram: 'ST',
    lightBackgroundArgb: 0xFFD8E4F0,
    lightForegroundArgb: 0xFF16334D,
    darkBackgroundArgb: 0xFF1D2F42,
    darkForegroundArgb: 0xFFD2E4F5,
  ),
  _CuratedBrandSpec(
    aliases: ['stripe'],
    monogram: 'SP',
    lightBackgroundArgb: 0xFFE3E0FF,
    lightForegroundArgb: 0xFF392B9E,
    darkBackgroundArgb: 0xFF2C245C,
    darkForegroundArgb: 0xFFE0DCFF,
  ),
  _CuratedBrandSpec(
    aliases: ['digitalocean'],
    monogram: 'DO',
    lightBackgroundArgb: 0xFFD6EBFF,
    lightForegroundArgb: 0xFF004B8C,
    darkBackgroundArgb: 0xFF123659,
    darkForegroundArgb: 0xFFCFE6FF,
  ),
  _CuratedBrandSpec(
    aliases: ['hetzner'],
    monogram: 'HZ',
    lightBackgroundArgb: 0xFFFCDDDD,
    lightForegroundArgb: 0xFF8C1414,
    darkBackgroundArgb: 0xFF4D1C1C,
    darkForegroundArgb: 0xFFFFD6D6,
  ),
  _CuratedBrandSpec(
    aliases: ['vercel'],
    monogram: 'VC',
    lightBackgroundArgb: 0xFFE6E6E8,
    lightForegroundArgb: 0xFF18181B,
    darkBackgroundArgb: 0xFF27272B,
    darkForegroundArgb: 0xFFF0F0F4,
  ),
  _CuratedBrandSpec(
    aliases: ['paypal'],
    monogram: 'PP',
    lightBackgroundArgb: 0xFFD9E6FF,
    lightForegroundArgb: 0xFF0F3B82,
    darkBackgroundArgb: 0xFF192F57,
    darkForegroundArgb: 0xFFD4E2FF,
  ),
  _CuratedBrandSpec(
    aliases: ['slack'],
    monogram: 'SL',
    lightBackgroundArgb: 0xFFF5DDF2,
    lightForegroundArgb: 0xFF5D1D55,
    darkBackgroundArgb: 0xFF451E40,
    darkForegroundArgb: 0xFFF5D6F1,
  ),
  _CuratedBrandSpec(
    aliases: ['telegram'],
    monogram: 'TG',
    lightBackgroundArgb: 0xFFD4EEFC,
    lightForegroundArgb: 0xFF0E4D73,
    darkBackgroundArgb: 0xFF16384D,
    darkForegroundArgb: 0xFFCCE9FA,
  ),
  _CuratedBrandSpec(
    aliases: ['signal'],
    monogram: 'SG',
    lightBackgroundArgb: 0xFFD9E8FF,
    lightForegroundArgb: 0xFF18488E,
    darkBackgroundArgb: 0xFF1B3359,
    darkForegroundArgb: 0xFFD4E4FF,
  ),
  _CuratedBrandSpec(
    aliases: ['linkedin'],
    monogram: 'IN',
    lightBackgroundArgb: 0xFFD6E9FA,
    lightForegroundArgb: 0xFF0A497A,
    darkBackgroundArgb: 0xFF16344E,
    darkForegroundArgb: 0xFFD1E7FA,
  ),
  _CuratedBrandSpec(
    aliases: ['reddit'],
    monogram: 'RD',
    lightBackgroundArgb: 0xFFFEE0D6,
    lightForegroundArgb: 0xFF8A280A,
    darkBackgroundArgb: 0xFF4D2114,
    darkForegroundArgb: 0xFFFFD9CC,
  ),
  _CuratedBrandSpec(
    aliases: ['x', 'twitter'],
    monogram: 'X',
    lightBackgroundArgb: 0xFFE3E7EC,
    lightForegroundArgb: 0xFF192129,
    darkBackgroundArgb: 0xFF242B33,
    darkForegroundArgb: 0xFFE4E9EF,
  ),
  _CuratedBrandSpec(
    aliases: ['fastmail'],
    monogram: 'FM',
    lightBackgroundArgb: 0xFFDAE6FF,
    lightForegroundArgb: 0xFF1A3D80,
    darkBackgroundArgb: 0xFF1D2F52,
    darkForegroundArgb: 0xFFD6E3FF,
  ),
  _CuratedBrandSpec(
    aliases: ['nextcloud'],
    monogram: 'NC',
    lightBackgroundArgb: 0xFFD4ECFA,
    lightForegroundArgb: 0xFF0B4E73,
    darkBackgroundArgb: 0xFF14374D,
    darkForegroundArgb: 0xFFCDE9F9,
  ),
  _CuratedBrandSpec(
    aliases: ['tailscale'],
    monogram: 'TS',
    lightBackgroundArgb: 0xFFE2E6EE,
    lightForegroundArgb: 0xFF222A3A,
    darkBackgroundArgb: 0xFF252D3B,
    darkForegroundArgb: 0xFFE0E6F2,
  ),
  _CuratedBrandSpec(
    aliases: ['namecheap'],
    monogram: 'NC',
    lightBackgroundArgb: 0xFFFEE1D4,
    lightForegroundArgb: 0xFF852B08,
    darkBackgroundArgb: 0xFF4A2313,
    darkForegroundArgb: 0xFFFFDACB,
  ),
  _CuratedBrandSpec(
    aliases: ['godaddy'],
    monogram: 'GD',
    lightBackgroundArgb: 0xFFD4F2E7,
    lightForegroundArgb: 0xFF0D523A,
    darkBackgroundArgb: 0xFF153B2E,
    darkForegroundArgb: 0xFFCCF0E2,
  ),
  _CuratedBrandSpec(
    aliases: ['apple', 'icloud'],
    monogram: 'AP',
    lightBackgroundArgb: 0xFFE5E8ED,
    lightForegroundArgb: 0xFF21262E,
    darkBackgroundArgb: 0xFF282D35,
    darkForegroundArgb: 0xFFE8ECF2,
  ),
  _CuratedBrandSpec(
    aliases: ['1password', 'onepassword'],
    monogram: '1P',
    lightBackgroundArgb: 0xFFD7E8FF,
    lightForegroundArgb: 0xFF124580,
    darkBackgroundArgb: 0xFF183254,
    darkForegroundArgb: 0xFFD1E5FF,
  ),
  _CuratedBrandSpec(
    aliases: ['npm'],
    monogram: 'NPM',
    lightBackgroundArgb: 0xFFFCDCDC,
    lightForegroundArgb: 0xFF881818,
    darkBackgroundArgb: 0xFF4C1D1D,
    darkForegroundArgb: 0xFFFFD6D6,
  ),
  _CuratedBrandSpec(
    aliases: ['sentry'],
    monogram: 'SN',
    lightBackgroundArgb: 0xFFEFE0FA,
    lightForegroundArgb: 0xFF512475,
    darkBackgroundArgb: 0xFF39214D,
    darkForegroundArgb: 0xFFEBD7FA,
  ),
];

const List<(int lightBg, int lightFg, int darkBg, int darkFg)>
_fallbackAvatarPalette = [
  (0xFFDFE6FF, 0xFF1E3269, 0xFF243154, 0xFFDCE4FF),
  (0xFFD5F1EE, 0xFF0F4C47, 0xFF193D3A, 0xFFCCEEEC),
  (0xFFD8F3DF, 0xFF144D28, 0xFF1B3D27, 0xFFD0EED8),
  (0xFFFAE8C8, 0xFF543809, 0xFF443217, 0xFFF8E0B4),
  (0xFFFBDCD6, 0xFF64221B, 0xFF4A231F, 0xFFFBD5CE),
  (0xFFF2DCF5, 0xFF531F5C, 0xFF3E2144, 0xFFF0D5F4),
  (0xFFD8EBFF, 0xFF123C66, 0xFF1B344D, 0xFFD2E7FF),
  (0xFFE8E1FF, 0xFF322368, 0xFF2E264F, 0xFFE4DCFF),
];

/// Resolves a curated brand monogram + Light/Dark tonal palette for well-known
/// issuers, falling back deterministically via FNV-1a for unknown issuers.
IssuerAvatarSpec resolveIssuerAvatar(String issuer, String accountName) {
  final normalized = issuer.trim().toLowerCase();
  if (normalized.isNotEmpty) {
    final tokens = normalized
        .split(RegExp(r'[\s._\-+@:/]+'))
        .where((token) => token.isNotEmpty)
        .toSet();
    final compact = normalized.replaceAll(RegExp(r'[^a-z0-9]'), '');

    for (final brand in _curatedBrands) {
      final matched = brand.aliases.any(
        (alias) =>
            compact == alias ||
            tokens.contains(alias) ||
            (alias.length >= 5 && compact.contains(alias)),
      );
      if (matched) {
        return IssuerAvatarSpec(
          monogram: brand.monogram,
          lightBackgroundArgb: brand.lightBackgroundArgb,
          lightForegroundArgb: brand.lightForegroundArgb,
          darkBackgroundArgb: brand.darkBackgroundArgb,
          darkForegroundArgb: brand.darkForegroundArgb,
          isCuratedBrand: true,
        );
      }
    }
  }

  var hash = 0x811C9DC5;
  for (final unit in normalized.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  final fallback = _fallbackAvatarPalette[hash % _fallbackAvatarPalette.length];
  return IssuerAvatarSpec(
    monogram: issuerMonogram(issuer, accountName),
    lightBackgroundArgb: fallback.$1,
    lightForegroundArgb: fallback.$2,
    darkBackgroundArgb: fallback.$3,
    darkForegroundArgb: fallback.$4,
    isCuratedBrand: false,
  );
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
