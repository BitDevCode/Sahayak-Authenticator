// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_sheet.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/account_otp_card.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 3 — Unlocked Vault Home with search, tag chips, grouped monospace
/// OTP cards, countdown rings, tap-to-copy, tap-to-reveal privacy mask, and
/// long-press account actions.
class VaultHomeScreen extends ConsumerStatefulWidget {
  const VaultHomeScreen({super.key});

  @override
  ConsumerState<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends ConsumerState<VaultHomeScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onCardTap(AccountOtpView item, bool isMasked) async {
    final l10n = AppLocalizations.of(context);
    if (isMasked) {
      ref.read(revealedAccountIdsProvider.notifier).toggle(item.account.id);
      return;
    }

    await ref
        .read(vaultHomeControllerProvider.notifier)
        .copyCode(rawCode: item.liveOtp.rawCode, label: item.account.issuer);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.homeCodeCopiedSnackbar)));
  }

  Future<void> _openAddSheet() async {
    final l10n = AppLocalizations.of(context);
    final added = await AccountEditorSheet.show(context);
    if (!mounted || added != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.editorAccountAddedSnackbar)),
    );
  }

  Future<void> _openAccountActions(AccountOtpView item) async {
    final l10n = AppLocalizations.of(context);
    final account = item.account;
    final messenger = ScaffoldMessenger.of(context);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                account.pinned ? Icons.push_pin_outlined : Icons.push_pin,
              ),
              title: Text(account.pinned ? l10n.actionUnpin : l10n.actionPin),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await ref
                    .read(vaultHomeControllerProvider.notifier)
                    .togglePin(account);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.actionEdit),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final updated = await AccountEditorSheet.show(
                  context,
                  editingAccount: account,
                );
                if (mounted && updated == true) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(l10n.editorAccountUpdatedSnackbar)),
                  );
                }
              },
            ),
            if (account.otpType == VaultOtpType.hotp)
              ListTile(
                leading: const Icon(Icons.refresh),
                title: Text(l10n.actionNextHotpCode),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await ref
                      .read(vaultHomeControllerProvider.notifier)
                      .incrementHotp(account.id);
                  if (mounted) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.homeHotpAdvancedSnackbar)),
                    );
                  }
                },
              ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                l10n.actionDelete,
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await _confirmDeleteAccount(account);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAccount(AccountSummary account) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.homeDeleteConfirmTitle(account.issuer)),
        content: Text(l10n.homeDeleteConfirmMessage(account.accountName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await ref
        .read(vaultHomeControllerProvider.notifier)
        .softDelete(account.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.homeAccountDeletedSnackbar)),
    );
  }

  Future<void> _lockVaultNow() async {
    ref.invalidate(vaultHomeControllerProvider);
    ref.invalidate(searchQueryProvider);
    ref.invalidate(selectedTagProvider);
    ref.invalidate(revealedAccountIdsProvider);
    await ref.read(vaultSessionProvider.notifier).lockNow();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final homeAsync = ref.watch(vaultHomeControllerProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final selectedTag = ref.watch(selectedTagProvider);
    final revealedIds = ref.watch(revealedAccountIdsProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final privacyMasked = prefs.privacyMaskByDefault;
    final compact = prefs.cardDensity == CardDensity.compact;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            key: const Key('home_privacy_toggle_button'),
            tooltip: privacyMasked
                ? l10n.homePrivacyModeDisableTooltip
                : l10n.homePrivacyModeEnableTooltip,
            onPressed: () async {
              ref.read(revealedAccountIdsProvider.notifier).hideAll();
              await ref
                  .read(appPreferencesProvider.notifier)
                  .setPrivacyMaskByDefault(enabled: !privacyMasked);
            },
            icon: Icon(
              privacyMasked
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
          IconButton(
            key: const Key('home_lock_button'),
            tooltip: l10n.actionLockVault,
            onPressed: _lockVaultNow,
            icon: const Icon(Icons.lock_outline),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('home_add_account_fab'),
        onPressed: _openAddSheet,
        icon: const Icon(Icons.add),
        label: Text(l10n.actionAddAccount),
      ),
      body: homeAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) {
          final msg = error is AppFailure
              ? error.localizedMessage(l10n)
              : l10n.errorUnexpected;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: AppSpacing.s48,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  Text(msg, textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.s16),
                  FilledButton(
                    onPressed: () => ref
                        .read(vaultHomeControllerProvider.notifier)
                        .refreshAccounts(),
                    child: Text(l10n.actionRetry),
                  ),
                ],
              ),
            ),
          );
        },
        data: (homeState) {
          final visibleItems = filterAndSortAccounts(
            items: homeState.items,
            query: searchQuery,
            selectedTag: selectedTag,
          );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16,
                  AppSpacing.s8,
                  AppSpacing.s16,
                  AppSpacing.s8,
                ),
                child: TextField(
                  key: const Key('home_search_field'),
                  controller: _searchController,
                  onChanged: (value) =>
                      ref.read(searchQueryProvider.notifier).setQuery(value),
                  decoration: InputDecoration(
                    hintText: l10n.homeSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.homeClearSearchTooltip,
                            onPressed: () {
                              _searchController.clear();
                              ref.read(searchQueryProvider.notifier).clear();
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
              ),
              if (homeState.availableTags.isNotEmpty)
                SizedBox(
                  height: AppSpacing.s48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.s8),
                        child: FilterChip(
                          selected: selectedTag == null,
                          label: Text(l10n.homeAllTagsChip),
                          onSelected: (_) => ref
                              .read(selectedTagProvider.notifier)
                              .select(null),
                        ),
                      ),
                      for (final tag in homeState.availableTags)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.s8),
                          child: FilterChip(
                            selected: selectedTag == tag,
                            label: Text(tag),
                            onSelected: (isSelected) => ref
                                .read(selectedTagProvider.notifier)
                                .select(isSelected ? tag : null),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: visibleItems.isEmpty
                    ? _buildEmptyState(
                        context: context,
                        l10n: l10n,
                        hasAccounts: homeState.items.isNotEmpty,
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final columns =
                              constraints.maxWidth >= AppSpacing.mediumMaxWidth
                              ? 3
                              : (constraints.maxWidth >=
                                        AppSpacing.compactMaxWidth
                                    ? 2
                                    : 1);
                          if (columns == 1) {
                            return ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.s16,
                                AppSpacing.s8,
                                AppSpacing.s16,
                                AppSpacing.s64 + AppSpacing.s24,
                              ),
                              itemCount: visibleItems.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: AppSpacing.s12),
                              itemBuilder: (context, index) {
                                final item = visibleItems[index];
                                final isMasked =
                                    privacyMasked &&
                                    !revealedIds.contains(item.account.id);
                                return AccountOtpCard(
                                  item: item,
                                  isMasked: isMasked,
                                  compact: compact,
                                  onTap: () => _onCardTap(item, isMasked),
                                  onLongPress: () => _openAccountActions(item),
                                  onIncrementHotp: () => ref
                                      .read(
                                        vaultHomeControllerProvider.notifier,
                                      )
                                      .incrementHotp(item.account.id),
                                );
                              },
                            );
                          }

                          return GridView.builder(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.s16,
                              AppSpacing.s8,
                              AppSpacing.s16,
                              AppSpacing.s64 + AppSpacing.s24,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  mainAxisSpacing: AppSpacing.s12,
                                  crossAxisSpacing: AppSpacing.s12,
                                  mainAxisExtent: compact ? 156 : 184,
                                ),
                            itemCount: visibleItems.length,
                            itemBuilder: (context, index) {
                              final item = visibleItems[index];
                              final isMasked =
                                  privacyMasked &&
                                  !revealedIds.contains(item.account.id);
                              return AccountOtpCard(
                                item: item,
                                isMasked: isMasked,
                                compact: compact,
                                onTap: () => _onCardTap(item, isMasked),
                                onLongPress: () => _openAccountActions(item),
                                onIncrementHotp: () => ref
                                    .read(vaultHomeControllerProvider.notifier)
                                    .incrementHotp(item.account.id),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool hasAccounts,
  }) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasAccounts ? Icons.search_off : Icons.verified_user_outlined,
              size: AppSpacing.s48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.s16),
            Text(
              hasAccounts
                  ? l10n.homeNoSearchResultsTitle
                  : l10n.homeEmptyTitle,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.s8),
            Text(
              hasAccounts
                  ? l10n.homeNoSearchResultsSubtitle
                  : l10n.homeEmptySubtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
