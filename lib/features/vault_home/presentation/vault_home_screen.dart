import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/user_activity_provider.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_sheet.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/account_otp_card.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 3 — Unlocked Vault Home with configurable top/bottom search, tag
/// chips, deterministic sorting, grouped/continuous monospace OTP cards,
/// isolated countdown rings, tap-to-copy visual feedback, tap-to-reveal privacy
/// masking with 5s auto-rehide, and long-press account actions.
class VaultHomeScreen extends ConsumerStatefulWidget {
  const VaultHomeScreen({super.key});

  @override
  ConsumerState<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends ConsumerState<VaultHomeScreen> {
  final _searchController = TextEditingController();
  String? _copiedAccountId;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onCardTap(AccountOtpView item, bool isMasked) async {
    final l10n = AppLocalizations.of(context);
    if (isMasked) {
      unawaited(HapticFeedback.selectionClick());
      ref.read(revealedAccountIdsProvider.notifier).toggle(item.account.id);
      return;
    }

    final failure = await ref
        .read(vaultHomeControllerProvider.notifier)
        .copyCode(rawCode: item.liveOtp.rawCode, label: item.account.issuer);
    if (!mounted) return;
    if (failure != null) {
      _showSnackBar(failure.localizedMessage(l10n));
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    _copiedResetTimer?.cancel();
    setState(() => _copiedAccountId = item.account.id);
    _copiedResetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() => _copiedAccountId = null);
    });

    _showSnackBar(l10n.homeCodeCopiedSnackbar);
  }

  Future<void> _advanceHotp(AccountSummary account) async {
    final controller = ref.read(vaultHomeControllerProvider.notifier);
    if (controller.isHotpAdvancing(account.id)) return;
    final l10n = AppLocalizations.of(context);
    final failure = await controller.incrementHotp(account.id);
    if (!mounted) return;
    if (failure != null) {
      _showSnackBar(failure.localizedMessage(l10n));
      return;
    }
    _showSnackBar(l10n.homeHotpAdvancedSnackbar);
  }

  Future<void> _openAddScanner() async {
    final l10n = AppLocalizations.of(context);
    final added = await context.push<bool>('/vault/add');
    if (!mounted || added != true) return;
    _showSnackBar(l10n.editorAccountAddedSnackbar);
  }

  Future<void> _openAccountActions(AccountOtpView item) async {
    final l10n = AppLocalizations.of(context);
    final account = item.account;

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
                final failure = await ref
                    .read(vaultHomeControllerProvider.notifier)
                    .togglePin(account);
                if (!mounted || failure == null) return;
                _showSnackBar(failure.localizedMessage(l10n));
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
                  _showSnackBar(l10n.editorAccountUpdatedSnackbar);
                }
              },
            ),
            if (account.otpType == VaultOtpType.hotp)
              ListTile(
                leading: const Icon(Icons.refresh),
                title: Text(l10n.actionNextHotpCode),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _advanceHotp(account);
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
    final failure = await ref
        .read(vaultHomeControllerProvider.notifier)
        .softDelete(account.id);
    if (!mounted) return;
    if (failure != null) {
      _showSnackBar(failure.localizedMessage(l10n));
      return;
    }
    _showSnackBar(l10n.homeAccountDeletedSnackbar);
  }

  Future<void> _lockVaultNow() {
    _copiedResetTimer?.cancel();
    return lockAndPurgeWithRef(ref);
  }

  Widget _buildSearchField(
    AppLocalizations l10n,
    ColorScheme colorScheme,
    String searchQuery,
  ) {
    final restBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide.none,
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide(color: colorScheme.primary),
    );

    return TextField(
      key: const Key('home_search_field'),
      controller: _searchController,
      onChanged: (value) {
        ref.read(userActivitySignalProvider.notifier).recordUserActivity();
        ref.read(searchQueryProvider.notifier).setQuery(value);
      },
      decoration: InputDecoration(
        hintText: l10n.homeSearchHint,
        filled: true,
        fillColor: colorScheme.surfaceContainerHigh,
        border: restBorder,
        enabledBorder: restBorder,
        focusedBorder: focusedBorder,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.homeClearSearchTooltip,
                onPressed: () {
                  unawaited(HapticFeedback.selectionClick());
                  _searchController.clear();
                  ref.read(searchQueryProvider.notifier).clear();
                },
                icon: const Icon(Icons.close),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final homeAsync = ref.watch(vaultHomeControllerProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final selectedTag = ref.watch(selectedTagProvider);
    final revealedIds = ref.watch(revealedAccountIdsProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final hideCodes = prefs.hideCodes;
    final compact = prefs.cardDensity == CardDensity.compact;
    final isBottomSearch = prefs.searchBarPosition == SearchBarPosition.bottom;
    final hasLoadedData = homeAsync.hasValue;
    final hasAccounts = homeAsync.value?.items.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            key: const Key('home_privacy_toggle_button'),
            tooltip: hideCodes
                ? l10n.homePrivacyModeDisableTooltip
                : l10n.homePrivacyModeEnableTooltip,
            onPressed: () async {
              ref.read(revealedAccountIdsProvider.notifier).hideAll();
              await ref
                  .read(appPreferencesProvider.notifier)
                  .setHideCodes(enabled: !hideCodes);
            },
            icon: Icon(
              hideCodes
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
      floatingActionButton: hasAccounts
          ? FloatingActionButton(
              key: const Key('home_add_account_fab'),
              tooltip: l10n.actionAddAccount,
              onPressed: _openAddScanner,
              child: const Icon(Icons.add),
            )
          : FloatingActionButton.extended(
              key: const Key('home_add_account_fab'),
              tooltip: l10n.actionAddAccount,
              onPressed: _openAddScanner,
              icon: const Icon(Icons.add),
              label: Text(l10n.actionAddAccount),
            ),
      bottomNavigationBar: isBottomSearch && hasLoadedData
          ? Material(
              key: const Key('home_bottom_search_dock'),
              color: colorScheme.surfaceContainerLow,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s8,
                    AppSpacing.s16,
                    AppSpacing.s8,
                  ),
                  child: _buildSearchField(l10n, colorScheme, searchQuery),
                ),
              ),
            )
          : null,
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
                    color: colorScheme.error,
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
            sortOrder: prefs.sortOrder,
          );

          return Column(
            children: [
              if (!isBottomSearch)
                Padding(
                  key: const Key('home_top_search_container'),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s8,
                    AppSpacing.s16,
                    AppSpacing.s8,
                  ),
                  child: _buildSearchField(l10n, colorScheme, searchQuery),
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
                                    hideCodes &&
                                    !revealedIds.contains(item.account.id);
                                return AccountOtpCard(
                                  item: item,
                                  syncedAtUnixS: homeState.syncedAtUnixS,
                                  isMasked: isMasked,
                                  compact: compact,
                                  digitStyle: prefs.digitStyle,
                                  animateCodeChange: prefs.animateCodeChange,
                                  justCopied:
                                      _copiedAccountId == item.account.id,
                                  onTap: () => _onCardTap(item, isMasked),
                                  onLongPress: () => _openAccountActions(item),
                                  onIncrementHotp: () =>
                                      unawaited(_advanceHotp(item.account)),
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
                                  mainAxisExtent: compact ? 164 : 192,
                                ),
                            itemCount: visibleItems.length,
                            itemBuilder: (context, index) {
                              final item = visibleItems[index];
                              final isMasked =
                                  hideCodes &&
                                  !revealedIds.contains(item.account.id);
                              return AccountOtpCard(
                                item: item,
                                syncedAtUnixS: homeState.syncedAtUnixS,
                                isMasked: isMasked,
                                compact: compact,
                                digitStyle: prefs.digitStyle,
                                animateCodeChange: prefs.animateCodeChange,
                                justCopied: _copiedAccountId == item.account.id,
                                onTap: () => _onCardTap(item, isMasked),
                                onLongPress: () => _openAccountActions(item),
                                onIncrementHotp: () =>
                                    unawaited(_advanceHotp(item.account)),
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
              hasAccounts ? l10n.homeNoSearchResultsTitle : l10n.homeEmptyTitle,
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
