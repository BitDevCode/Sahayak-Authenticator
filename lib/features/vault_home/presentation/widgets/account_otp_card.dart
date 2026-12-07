// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/app/theme/app_theme.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Material 3 OTP account card supporting 200% font scale, grouped monospace
/// tabular digits, privacy tap-to-reveal masking, tap-to-copy, and HOTP advance.
///
/// Isolates per-second TOTP countdown updates inside dedicated leaf `Consumer`
/// + `RepaintBoundary` subtrees so ticking never rebuilds or repaints the full
/// card or account list.
class AccountOtpCard extends StatelessWidget {
  const AccountOtpCard({
    required this.item,
    required this.syncedAtUnixS,
    required this.isMasked,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
    required this.onIncrementHotp,
    super.key,
  });

  final AccountOtpView item;
  final int syncedAtUnixS;
  final bool isMasked;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onIncrementHotp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final account = item.account;
    final otp = item.liveOtp;

    final displayedCode = isMasked
        ? l10n.homePrivacyMaskedCode
        : (otp.formattedCode.isNotEmpty
              ? otp.formattedCode
              : formatGroupedOtpCode(otp.rawCode));

    final cardPadding = compact ? AppSpacing.s12 : AppSpacing.s16;

    return Semantics(
      button: true,
      label: l10n.homeAccountCardSemantic(account.issuer, account.accountName),
      child: Card(
        key: Key('account_card_${account.id}'),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.all(cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (account.pinned) ...[
                                Icon(
                                  Icons.push_pin,
                                  size: 16,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: AppSpacing.s4),
                              ],
                              Expanded(
                                child: Text(
                                  account.issuer,
                                  style: theme.textTheme.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.s4),
                          Text(
                            account.accountName,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    if (account.otpType == VaultOtpType.totp)
                      _LiveTotpCountdownBadge(
                        accountId: account.id,
                        liveOtp: otp,
                        periodSeconds: account.period,
                        syncedAtUnixS: syncedAtUnixS,
                        size: compact ? 40 : 44,
                      )
                    else
                      IconButton.filledTonal(
                        key: Key('hotp_next_button_${account.id}'),
                        tooltip: l10n.actionNextHotpCode,
                        onPressed: onIncrementHotp,
                        icon: const Icon(Icons.refresh),
                      ),
                  ],
                ),
                SizedBox(height: compact ? AppSpacing.s8 : AppSpacing.s12),
                Row(
                  children: [
                    Expanded(
                      child: _OtpCodeDisplay(
                        accountId: account.id,
                        displayedCode: displayedCode,
                        liveOtp: otp,
                        periodSeconds: account.period,
                        syncedAtUnixS: syncedAtUnixS,
                        isTotp: account.otpType == VaultOtpType.totp,
                        isMasked: isMasked,
                        compact: compact,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    Icon(
                      isMasked
                          ? Icons.visibility_outlined
                          : Icons.content_copy_outlined,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                if (account.otpType == VaultOtpType.hotp ||
                    account.tags.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.s8),
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s4,
                    children: [
                      if (account.otpType == VaultOtpType.hotp)
                        Chip(
                          label: Text(
                            l10n.homeHotpLabel(account.counter),
                            style: theme.textTheme.labelSmall,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      for (final tag in account.tags)
                        Chip(
                          label: Text(tag, style: theme.textTheme.labelSmall),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Isolated leaf widget subscribing to `totpClockProvider` so only this 44dp
/// countdown ring repaints each second.
class _LiveTotpCountdownBadge extends ConsumerWidget {
  const _LiveTotpCountdownBadge({
    required this.accountId,
    required this.liveOtp,
    required this.periodSeconds,
    required this.syncedAtUnixS,
    required this.size,
  });

  final String accountId;
  final LiveOtp liveOtp;
  final int periodSeconds;
  final int syncedAtUnixS;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nowUnixS = ref.watch(totpClockProvider);
    final countdown = computeTotpCountdown(
      liveOtp: liveOtp,
      periodSeconds: periodSeconds,
      syncedAtUnixS: syncedAtUnixS,
      nowUnixS: nowUnixS,
    );

    return OtpCountdownRing(
      key: Key('countdown_ring_$accountId'),
      remainingSeconds: countdown.remainingSeconds,
      progress: countdown.progress,
      isExpiringSoon: countdown.isExpiringSoon,
      size: size,
    );
  }
}

/// Rebuilds only when the `< 5s` expiring-soon color flag actually flips.
class _OtpCodeDisplay extends ConsumerWidget {
  const _OtpCodeDisplay({
    required this.accountId,
    required this.displayedCode,
    required this.liveOtp,
    required this.periodSeconds,
    required this.syncedAtUnixS,
    required this.isTotp,
    required this.isMasked,
    required this.compact,
  });

  final String accountId;
  final String displayedCode;
  final LiveOtp liveOtp;
  final int periodSeconds;
  final int syncedAtUnixS;
  final bool isTotp;
  final bool isMasked;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expiringSoon = !isMasked && isTotp
        ? ref.watch(
            totpClockProvider.select(
              (nowUnixS) => computeTotpCountdown(
                liveOtp: liveOtp,
                periodSeconds: periodSeconds,
                syncedAtUnixS: syncedAtUnixS,
                nowUnixS: nowUnixS,
              ).isExpiringSoon,
            ),
          )
        : false;

    return FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: Text(
        displayedCode,
        key: Key('otp_code_$accountId'),
        style: AppTheme.otpCodeStyle(
          context,
          expiringSoon: expiringSoon,
          compact: compact,
        ),
      ),
    );
  }
}
