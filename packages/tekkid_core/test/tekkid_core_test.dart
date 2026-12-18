import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tekkid_core/tekkid_core.dart';

class _FakeConsentPort implements ConsentPort {
  final ConsentSnapshot gatherResult;
  final ConsentSnapshot privacyResult;

  const _FakeConsentPort({
    required this.gatherResult,
    required this.privacyResult,
  });

  @override
  Future<ConsentSnapshot> gatherConsent() async => gatherResult;

  @override
  Future<ConsentSnapshot> showPrivacyOptionsForm() async => privacyResult;
}

void main() {
  group('TekKidLogger', () {
    test('enforces ring buffer capacity and streams entries', () async {
      final logger = TekKidLogger(maxEntries: 2, consoleOutput: false);
      final streamed = <String>[];
      final sub = logger.stream.listen((e) => streamed.add(e.message));

      logger.debug('T', 'one');
      logger.info('T', 'two');
      logger.warning('T', 'three');

      await Future<void>.delayed(Duration.zero);
      expect(logger.entries.map((e) => e.message).toList(), ['two', 'three']);
      expect(streamed, ['one', 'two', 'three']);

      await sub.cancel();
      await logger.dispose();
    });
  });

  group('AppLifecycleHub', () {
    test('tracks foreground sessions and accumulated duration', () async {
      var now = DateTime.utc(2026, 12, 15, 10, 0, 0);
      final hub = AppLifecycleHub(nowProvider: () => now);
      final transitions = <TekKidLifecycleTransition>[];
      final sub = hub.transitions.listen(transitions.add);

      expect(hub.sessionCount, 1);
      expect(hub.isInForeground, isTrue);

      now = now.add(const Duration(seconds: 30));
      hub.handleLifecycleState(AppLifecycleState.paused);
      expect(hub.isInForeground, isFalse);
      expect(hub.totalForegroundDuration, const Duration(seconds: 30));

      now = now.add(const Duration(seconds: 45));
      expect(hub.lastBackgroundDuration, const Duration(seconds: 45));

      hub.handleLifecycleState(AppLifecycleState.resumed);
      expect(hub.isInForeground, isTrue);
      expect(hub.sessionCount, 2);

      now = now.add(const Duration(seconds: 10));
      expect(hub.totalForegroundDuration, const Duration(seconds: 40));

      await Future<void>.delayed(Duration.zero);
      expect(transitions, [
        TekKidLifecycleTransition.backgrounded,
        TekKidLifecycleTransition.resumed,
      ]);

      await sub.cancel();
      await hub.dispose();
    });
  });

  group('Storage (KeyValueStore & TekKidDatabase)', () {
    test('isolates namespaces and dumps/clears keys', () async {
      final kv = InMemoryKeyValueStore();
      await kv.setString('k1', 'v1', namespace: 'ads');
      await kv.setInt('k2', 42, namespace: 'ads');
      await kv.setBool('k1', true, namespace: 'economy');

      expect(kv.getString('k1', namespace: 'ads'), 'v1');
      expect(kv.getBool('k1', namespace: 'economy'), isTrue);
      expect(kv.dumpNamespace('ads'), {'k1': 'v1', 'k2': 42});

      await kv.clearNamespace('ads');
      expect(kv.dumpNamespace('ads'), isEmpty);
      expect(kv.getBool('k1', namespace: 'economy'), isTrue);
    });

    test(
      'InMemoryTekKidDatabase stores, queries by recency, and deletes',
      () async {
        final db = InMemoryTekKidDatabase();
        await db.open();

        await db.putRecord('orders', 'ord_1', {
          'sku': 'remove_ads',
        }, updatedAtMs: 100);
        await db.putRecord('orders', 'ord_2', {
          'sku': 'coins_500',
        }, updatedAtMs: 200);
        await db.putRecord('orders', 'ord_3', {
          'sku': 'beginner',
        }, updatedAtMs: 150);

        final single = await db.getRecord('orders', 'ord_2');
        expect(single?.data['sku'], 'coins_500');

        final recent = await db.listRecords('orders', limit: 2);
        expect(recent.map((r) => r.key).toList(), ['ord_2', 'ord_3']);

        await db.deleteRecord('orders', 'ord_2');
        expect(await db.getRecord('orders', 'ord_2'), isNull);

        await db.clearTable('orders');
        expect(await db.listRecords('orders'), isEmpty);
        await db.close();
      },
    );
  });

  group('ServerTimeService', () {
    test('syncs offset from HTTP Date header and detects clock skew', () async {
      final deviceUtc = DateTime.utc(2026, 12, 15, 10, 0, 0);
      final kv = InMemoryKeyValueStore();
      final client = MockClient((request) async {
        return http.Response(
          '',
          200,
          headers: {'date': 'Tue, 15 Dec 2026 10:05:00 GMT'},
        );
      });

      final service = ServerTimeService(
        endpoint: Uri.parse('https://cdn.example.com/health'),
        httpClient: client,
        kvStore: kv,
        deviceNowUtc: () => deviceUtc,
      );

      final ok = await service.sync();
      expect(ok, isTrue);
      expect(service.hasSynced, isTrue);
      expect(service.clockOffset, const Duration(minutes: 5));
      expect(service.isClockSkewed, isTrue);
      expect(service.nowUtc(), DateTime.utc(2026, 12, 15, 10, 5, 0));

      // Restores persisted offset on next cold start before network sync.
      final restored = ServerTimeService(
        endpoint: Uri.parse('https://cdn.example.com/health'),
        httpClient: client,
        kvStore: kv,
        deviceNowUtc: () => deviceUtc,
      );
      expect(restored.clockOffset, const Duration(minutes: 5));
    });

    test('parses JSON timestamp payloads', () async {
      final deviceUtc = DateTime.utc(2026, 12, 15, 10, 0, 0);
      final serverUtc = DateTime.utc(2026, 12, 15, 10, 0, 12);
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 405);
        }
        return http.Response(
          '{"timestamp": ${serverUtc.millisecondsSinceEpoch}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ServerTimeService(
        endpoint: Uri.parse('https://api.example.com/time'),
        httpClient: client,
        deviceNowUtc: () => deviceUtc,
      );

      final ok = await service.sync();
      expect(ok, isTrue);
      expect(service.clockOffset, const Duration(seconds: 12));
      expect(service.isClockSkewed, isFalse);
    });
  });

  group('StartupCoordinator & TekKidSdk', () {
    tearDown(() async {
      await TekKidSdk.resetForTesting();
    });

    test('runs phases in order and isolates non-fatal task errors', () async {
      final events = <String>[];
      final coordinator = StartupCoordinator();

      coordinator.registerAll([
        StartupTask(
          id: 'crit_1',
          phase: StartupPhase.critical,
          run: () async => events.add('crit_1'),
        ),
        StartupTask(
          id: 'playable_1',
          phase: StartupPhase.firstPlayable,
          run: () async => events.add('playable_1'),
        ),
        StartupTask(
          id: 'bg_fail',
          phase: StartupPhase.background,
          run: () async => throw Exception('transient failure'),
        ),
        StartupTask(
          id: 'bg_ok',
          phase: StartupPhase.background,
          run: () async => events.add('bg_ok'),
        ),
      ]);

      await coordinator.runCritical();
      expect(events, ['crit_1']);

      await coordinator.runFirstPlayable();
      expect(events, ['crit_1', 'playable_1']);

      await coordinator.runBackground();
      expect(events, ['crit_1', 'playable_1', 'bg_ok']);
      expect(coordinator.report.allSucceeded, isFalse);
      expect(
        coordinator.results.firstWhere((r) => r.id == 'bg_fail').succeeded,
        isFalse,
      );
    });

    test('TekKidSdk.initialize wires core services cleanly', () async {
      final sdk = await TekKidSdk.initialize(
        config: const TekKidConfig(
          appId: 'demo_game',
          environment: TekKidEnvironment.development,
          attachLifecycleObserver: false,
          enableDebugLogs: false,
        ),
        kvStore: InMemoryKeyValueStore(),
        database: InMemoryTekKidDatabase(),
        consentPort: const _FakeConsentPort(
          gatherResult: ConsentSnapshot(
            status: ConsentStatus.obtained,
            canRequestAds: true,
            canCollectAnalytics: true,
          ),
          privacyResult: ConsentSnapshot(
            status: ConsentStatus.denied,
            canRequestAds: false,
            canCollectAnalytics: false,
          ),
        ),
      );

      expect(TekKidSdk.isInitialized, isTrue);
      expect(TekKidSdk.instance, same(sdk));

      await sdk.startup.runBackground();
      expect(sdk.consent.canRequestAds, isTrue);
      expect(sdk.consent.current.status, ConsentStatus.obtained);

      final updated = await sdk.consent.openPrivacyOptions();
      expect(updated.canRequestAds, isFalse);
    });
  });
}
