import 'package:flutter/material.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/app/theme/app_theme.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Material 3 OTP account card supporting 200% font scale, grouped monospace
/// tabular digits, privacy tap-to-reveal masking, tap-to-copy, and HOTP advance.
class AccountOtpCard extends StatelessWidget {
  const AccountOtpCard({
    required this.item,
    required this.isMasked,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
    required this.onIncrementHotp,
    super.key,
  });

  final AccountOtpView item;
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
                      OtpCountdownRing(
                        key: Key('countdown_ring_${account.id}'),
                        remainingSeconds: otp.remainingSeconds,
                        progress: otp.progress,
                        isExpiringSoon: otp.isExpiringSoon,
                        size: compact ? 40 : 44,
                      )
                    else
                      IconButton.tonal(
                        key: Key('hotp_next_button_${account.id}'),
                        tooltip: l10n.actionNextHotpCode,
                        onPressed: onIncrementHotp,
                        icon: const Icon(Icons.refresh),
                      ),
                  ],
                ),
                SizedBox(height: compact ? AppSpacing.s8 : AppSpacing.s12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          displayedCode,
                          key: Key('otp_code_${account.id}'),
                          style: AppTheme.otpCodeStyle(
                            context,
                            expiringSoon:
                                !isMasked &&
                                account.otpType == VaultOtpType.totp &&
                                otp.isExpiringSoon,
                            compact: compact,
                          ),
                        ),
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
