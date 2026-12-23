// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/features/vault_home/presentation/widgets/countdown_ring.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

void main() {
  testWidgets(
    'OtpCountdownRing announces remaining time once without duplicate numeric child node',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: OtpCountdownRing(
                remainingSeconds: 25,
                progress: 25 / 30,
                isExpiringSoon: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('25 seconds remaining'), findsOneWidget);
        expect(find.bySemanticsLabel('25'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('25')), findsOneWidget);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
