// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/app/startup_error_app.dart';

void main() {
  testWidgets(
    'StartupErrorApp shows localized error and triggers Retry at 2.0x text scale',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      var retryCalls = 0;
      await tester.pumpWidget(StartupErrorApp(onRetry: () => retryCalls += 1));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Unable to start Sahayak'), findsOneWidget);
      expect(
        find.text('Local vault initialization failed. Tap Retry to try again.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('startup_retry_button')));
      await tester.pump();
      expect(retryCalls, 1);

      await tester.pumpWidget(
        StartupErrorApp(isRetrying: true, onRetry: () => retryCalls += 1),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('startup_retry_button')));
      await tester.pump();
      expect(retryCalls, 1);
    },
  );
}
