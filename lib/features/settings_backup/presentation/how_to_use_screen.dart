// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Offline in-app guide explaining QR scanning, tap-to-copy, Hide Codes,
/// biometrics, auto-lock, encrypted `.sahayak` backups, and device transfers.
class HowToUseScreen extends StatelessWidget {
  const HowToUseScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sections = <({IconData icon, String title, String body})>[
      (
        icon: Icons.qr_code_scanner_outlined,
        title: l10n.howToUseAddAccountsTitle,
        body: l10n.howToUseAddAccountsBody,
      ),
      (
        icon: Icons.visibility_off_outlined,
        title: l10n.howToUseCopyHideTitle,
        body: l10n.howToUseCopyHideBody,
      ),
      (
        icon: Icons.fingerprint,
        title: l10n.howToUseLockTitle,
        body: l10n.howToUseLockBody,
      ),
      (
        icon: Icons.folder_zip_outlined,
        title: l10n.howToUseBackupTitle,
        body: l10n.howToUseBackupBody,
      ),
      (
        icon: Icons.devices_outlined,
        title: l10n.howToUseTransferTitle,
        body: l10n.howToUseTransferBody,
      ),
    ];

    return Scaffold(
      key: const Key('how_to_use_screen'),
      appBar: AppBar(title: Text(l10n.howToUseTitle)),
      body: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.s16),
        itemCount: sections.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s12),
        itemBuilder: (context, index) {
          final section = sections[index];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: _GuideCard(
                icon: section.icon,
                title: section.title,
                body: section.body,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: colorScheme.primary),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s8),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
