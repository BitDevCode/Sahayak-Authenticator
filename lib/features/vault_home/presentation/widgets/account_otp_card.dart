import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/app/theme/app_theme.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Material 3 OTP account card supporting 200% font scale, circular issuer
/// monogram badges, grouped/continuous monospace tabular digits, optional code
/// rollover animation, tap-to-reveal privacy masking without accessibility
/// leakage, tap-to-copy visual feedback, and HOTP advance.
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
    this.digitStyle = OtpDigitStyle.grouped,
    this.animateCodeChange = true,
    this.justCopied = false,
    super.key,
  });

  final AccountOtpView item;
  final int syncedAtUnixS;
  final bool isMasked;
  final bool compact;
  final OtpDigitStyle digitStyle;
  final bool animateCodeChange;
  final bool justCopied;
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

    // Never place raw OTP digits into the widget or semantics tree while masked.
    final displayedCode = isMasked
        ? formatMaskedOtpCode(digits: account.digits, digitStyle: digitStyle)
        : formatOtpCode(
            otp.rawCode.isNotEmpty ? otp.rawCode : otp.formattedCode,
            digitStyle: digitStyle,
          );

    final cardPadding = compact ? AppSpacing.s12 : AppSpacing.s16;
    final badgeSize = compact ? 36.0 : 40.0;
    final avatar = resolveIssuerAvatar(account.issuer, account.accountName);
    final isDark = theme.brightness == Brightness.dark;
    final avatarBackground = Color(
      isDark ? avatar.darkBackgroundArgb : avatar.lightBackgroundArgb,
    );
    final avatarForeground = Color(
      isDark ? avatar.darkForegroundArgb : avatar.lightForegroundArgb,
    );
    final isAmoled = colorScheme.surface == Colors.black;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Card(
        key: Key('account_card_${account.id}'),
        color: colorScheme.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          side: isAmoled
              ? BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                )
              : BorderSide.none,
        ),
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
                  children: [
                    ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: badgeSize,
                        child: DecoratedBox(
                          key: Key('account_monogram_${account.id}'),
                          decoration: BoxDecoration(
                            color: avatarBackground,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s4,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  avatar.monogram,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: avatarForeground,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    Expanded(
                      child: Semantics(
                        container: true,
                        header: true,
                        label: l10n.homeAccountHeaderSemantic(
                          account.issuer,
                          account.accountName,
                        ),
                        excludeSemantics: true,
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
                            const SizedBox(height: 2),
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
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    if (account.otpType == VaultOtpType.totp)
                      RepaintBoundary(
                        child: _LiveTotpCountdownBadge(
                          accountId: account.id,
                          liveOtp: otp,
                          periodSeconds: account.period,
                          syncedAtUnixS: syncedAtUnixS,
                          size: compact ? 40 : 44,
                        ),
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
                      child: isMasked
                          ? Semantics(
                              container: true,
                              label: l10n.homeCodeHiddenSemantic,
                              excludeSemantics: true,
                              child: _OtpCodeDisplay(
                                accountId: account.id,
                                displayedCode: displayedCode,
                                liveOtp: otp,
                                periodSeconds: account.period,
                                syncedAtUnixS: syncedAtUnixS,
                                isTotp: account.otpType == VaultOtpType.totp,
                                isMasked: true,
                                compact: compact,
                                animateCodeChange: animateCodeChange,
                              ),
                            )
                          : _OtpCodeDisplay(
                              accountId: account.id,
                              displayedCode: displayedCode,
                              liveOtp: otp,
                              periodSeconds: account.period,
                              syncedAtUnixS: syncedAtUnixS,
                              isTotp: account.otpType == VaultOtpType.totp,
                              isMasked: false,
                              compact: compact,
                              animateCodeChange: animateCodeChange,
                            ),
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    Semantics(
                      container: true,
                      button: true,
                      label: isMasked
                          ? l10n.homeRevealCodeSemantic(
                              account.issuer,
                              account.accountName,
                            )
                          : l10n.homeCopyCodeSemantic(
                              account.issuer,
                              account.accountName,
                            ),
                      excludeSemantics: true,
                      child: AnimatedSwitcher(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: justCopied && !isMasked
                            ? Material(
                                key: Key('account_copied_pill_${account.id}'),
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: onTap,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusPill,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: AppSpacing.minTouchTarget,
                                      minHeight: AppSpacing.minTouchTarget,
                                    ),
                                    child: Center(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: colorScheme.primaryContainer,
                                          borderRadius: BorderRadius.circular(
                                            AppSpacing.radiusPill,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppSpacing.s12,
                                            vertical: AppSpacing.s4,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.check_rounded,
                                                size: 16,
                                                color: colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.s4,
                                              ),
                                              Text(
                                                l10n.homeCodeCopiedPill,
                                                maxLines: 1,
                                                style: theme
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      color: colorScheme
                                                          .onPrimaryContainer,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : IconButton(
                                key: Key('account_action_button_${account.id}'),
                                tooltip: isMasked
                                    ? l10n.actionRevealCode
                                    : l10n.actionCopyCode,
                                onPressed: onTap,
                                icon: Icon(
                                  isMasked
                                      ? Icons.visibility_outlined
                                      : Icons.content_copy_outlined,
                                  size: 20,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                      ),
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
                          backgroundColor: colorScheme.surfaceContainerHigh,
                          side: BorderSide.none,
                          visualDensity: VisualDensity.compact,
                        ),
                      for (final tag in account.tags)
                        Chip(
                          label: Text(tag, style: theme.textTheme.labelSmall),
                          backgroundColor: colorScheme.surfaceContainerHigh,
                          side: BorderSide.none,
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

/// Rebuilds only when the `<= 5s` expiring-soon color flag actually flips.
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
    required this.animateCodeChange,
  });

  final String accountId;
  final String displayedCode;
  final LiveOtp liveOtp;
  final int periodSeconds;
  final int syncedAtUnixS;
  final bool isTotp;
  final bool isMasked;
  final bool compact;
  final bool animateCodeChange;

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

    final codeText = Text(
      displayedCode,
      key: Key('otp_code_$accountId'),
      style: AppTheme.otpCodeStyle(
        context,
        expiringSoon: expiringSoon,
        compact: compact,
        isMasked: isMasked,
      ),
    );

    final animatedCode = _AnimatedOtpCodeText(
      displayedCode: displayedCode,
      animateCodeChange: animateCodeChange,
      child: codeText,
    );

    final content = isMasked
        ? DecoratedBox(
            key: Key('otp_masked_pill_$accountId'),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s4,
              ),
              child: animatedCode,
            ),
          )
        : animatedCode;

    return FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: content,
    );
  }
}

/// Lightweight GPU-friendly fade + micro-slide transition triggered strictly
/// when [displayedCode] changes and [animateCodeChange] is enabled.
///
/// Keeps strictly one [child] in the widget tree so digits never overlap and
/// semantic/test keys remain unique during transitions.
class _AnimatedOtpCodeText extends StatefulWidget {
  const _AnimatedOtpCodeText({
    required this.displayedCode,
    required this.animateCodeChange,
    required this.child,
  });

  final String displayedCode;
  final bool animateCodeChange;
  final Widget child;

  @override
  State<_AnimatedOtpCodeText> createState() => _AnimatedOtpCodeTextState();
}

class _AnimatedOtpCodeTextState extends State<_AnimatedOtpCodeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1,
    );
    _curved = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _opacity = Tween<double>(begin: 0.2, end: 1).animate(_curved);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(_curved);
  }

  @override
  void didUpdateWidget(covariant _AnimatedOtpCodeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animateCodeChange || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    if (oldWidget.displayedCode != widget.displayedCode) {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animateCodeChange || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}
