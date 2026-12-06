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
  const VaultHomeState({required this.items, required this.availableTags});

  final List<AccountOtpView> items;
  final List<String> availableTags;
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
