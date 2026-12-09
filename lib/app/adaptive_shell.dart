// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Adaptive Material 3 navigation shell:
/// - Compact (`< 600dp`): bottom `NavigationBar`
/// - Medium (`600–839dp`): compact `NavigationRail`
/// - Expanded (`>= 840dp`): extended `NavigationRail` ready for tablets/desktop
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({
    required this.currentLocation,
    required this.child,
    super.key,
  });

  final String currentLocation;
  final Widget child;

  int get _selectedIndex => currentLocation.startsWith('/settings') ? 1 : 0;

  void _onDestinationSelected(BuildContext context, int index) {
    if (index == 0) {
      context.go('/vault');
    } else {
      context.go('/settings');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selectedIndex = _selectedIndex;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < AppSpacing.compactMaxWidth) {
          return Scaffold(
            body: child,
            bottomNavigationBar: NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (idx) =>
                  _onDestinationSelected(context, idx),
              destinations: [
                NavigationDestination(
                  key: const Key('nav_vault_destination'),
                  icon: const Icon(Icons.shield_outlined),
                  selectedIcon: const Icon(Icons.shield),
                  label: l10n.navVault,
                ),
                NavigationDestination(
                  key: const Key('nav_settings_destination'),
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings),
                  label: l10n.navSettings,
                ),
              ],
            ),
          );
        }

        final isExpanded = width >= AppSpacing.mediumMaxWidth;
        return Scaffold(
          body: Row(
            children: [
              NavigationRail(
                extended: isExpanded,
                selectedIndex: selectedIndex,
                onDestinationSelected: (idx) =>
                    _onDestinationSelected(context, idx),
                labelType: isExpanded
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.selected,
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(
                      Icons.shield_outlined,
                      key: Key('nav_vault_icon'),
                    ),
                    selectedIcon: const Icon(Icons.shield),
                    label: Text(l10n.navVault),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(
                      Icons.settings_outlined,
                      key: Key('nav_settings_icon'),
                    ),
                    selectedIcon: const Icon(Icons.settings),
                    label: Text(l10n.navSettings),
                  ),
                ],
              ),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(child: child),
            ],
          ),
        );
      },
    );
  }
}
