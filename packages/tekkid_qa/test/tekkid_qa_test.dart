import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tekkid_analytics/tekkid_analytics.dart';
import 'package:tekkid_core/tekkid_core.dart';
import 'package:tekkid_qa/tekkid_qa.dart';

void main() {
  tearDown(() async {
    await TekKidSdk.resetForTesting();
  });

  testWidgets(
    'TekKidQaPanel renders Health, Analytics, Logs, and Actions tabs',
    (tester) async {
      final sdk = await TekKidSdk.initialize(
        config: const TekKidConfig(
          appId: 'qa_test_game',
          attachLifecycleObserver: false,
          enableDebugLogs: false,
        ),
        kvStore: InMemoryKeyValueStore(),
        database: InMemoryTekKidDatabase(),
        consentPort: const NoOpConsentPort(),
      );

      final sink = DebugAnalyticsSink();
      final hub = AnalyticsHub(sinks: [sink]);
      await hub.logEvent(TekKidStandardEvents.appOpen);

      var actionRan = false;
      await tester.pumpWidget(
        MaterialApp(
          home: TekKidQaPanel(
            sdk: sdk,
            analyticsSink: sink,
            customActions: [
              TekKidQaAction(
                label: 'Trigger Test Win',
                onTap: () async => actionRan = true,
              ),
            ],
          ),
        ),
      );

      expect(find.text('TekKid QA • qa_test_game'), findsOneWidget);
      expect(find.text('qa_test_game'), findsOneWidget);

      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text(TekKidStandardEvents.appOpen), findsOneWidget);

      await tester.tap(find.text('Actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trigger Test Win'));
      await tester.pump();
      expect(actionRan, isTrue);

      await sink.dispose();
    },
  );
}
