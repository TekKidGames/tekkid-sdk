import 'package:flutter_test/flutter_test.dart';
import 'package:tekkid_analytics/tekkid_analytics.dart';
import 'package:tekkid_core/tekkid_core.dart';

void main() {
  group('AnalyticsHub & Sinks', () {
    test(
      'merges super properties, drops nulls, and respects consent toggle',
      () async {
        final debugSink = DebugAnalyticsSink();
        final hub = AnalyticsHub(sinks: [debugSink]);

        hub.setSuperProperties({'app_id': 'demo_game', 'user_level': 5});

        await hub.logEvent(
          TekKidStandardEvents.gameWin,
          parameters: {'score': 1250, 'ignored': null},
        );

        expect(debugSink.events, hasLength(1));
        final ev = debugSink.events.first;
        expect(ev.name, TekKidStandardEvents.gameWin);
        expect(ev.parameters, {
          'app_id': 'demo_game',
          'user_level': 5,
          'score': 1250,
        });

        await hub.setCollectionEnabled(false);
        await hub.logEvent(TekKidStandardEvents.gameStart);
        expect(debugSink.events, hasLength(1));

        await debugSink.dispose();
      },
    );

    test(
      'FirebaseAnalyticsSink.sanitizeParameters normalizes types and lengths',
      () {
        final sanitized = FirebaseAnalyticsSink.sanitizeParameters({
          'is_no_ads': true,
          'score': 42,
          'long_text': 'a' * 150,
        });
        expect(sanitized['is_no_ads'], 1);
        expect(sanitized['score'], 42);
        expect((sanitized['long_text'] as String).length, 100);
      },
    );
  });

  group('CrashReporter', () {
    test('records errors and attaches logger breadcrumbs', () async {
      final logger = TekKidLogger(consoleOutput: false);
      final crash = InMemoryCrashReporter();
      final sub = crash.installGlobalHandlers(logger: logger);

      logger.info('Game', 'Started daily deal');
      await Future<void>.delayed(Duration.zero);
      expect(crash.breadcrumbs, hasLength(1));
      expect(crash.breadcrumbs.first, contains('Started daily deal'));

      await crash.recordError(
        StateError('boom'),
        StackTrace.current,
        reason: 'unit test',
        fatal: true,
      );
      expect(crash.crashes, hasLength(1));
      expect(crash.crashes.first.fatal, isTrue);

      await sub?.cancel();
      await logger.dispose();
    });
  });

  group('AbTestManager', () {
    test(
      'assigns deterministically, logs exposure once, and honors overrides',
      () async {
        final kv = InMemoryKeyValueStore();
        final debugSink = DebugAnalyticsSink();
        final hub = AnalyticsHub(sinks: [debugSink]);

        final ab = AbTestManager(
          kvStore: kv,
          analytics: hub,
          installIdOverride: 'device-12345',
        );
        ab.registerExperiment(
          const AbExperiment(
            id: 'interstitial_cadence',
            variants: ['control', 'fast', 'gentle'],
            defaultVariant: 'control',
          ),
        );

        final v1 = ab.getVariant('interstitial_cadence');
        final v2 = ab.getVariant('interstitial_cadence');
        expect(v1, v2);
        expect(['control', 'fast', 'gentle'], contains(v1));

        await Future<void>.delayed(Duration.zero);
        expect(debugSink.events, hasLength(1));
        expect(
          debugSink.events.first.name,
          TekKidStandardEvents.experimentExposure,
        );
        expect(debugSink.events.first.parameters['variant'], v1);

        await ab.setOverride('interstitial_cadence', 'gentle');
        expect(ab.getVariant('interstitial_cadence'), 'gentle');

        await Future<void>.delayed(Duration.zero);
        expect(debugSink.events, hasLength(2));
        expect(debugSink.events.last.parameters['source'], 'override');

        await debugSink.dispose();
      },
    );
  });
}
