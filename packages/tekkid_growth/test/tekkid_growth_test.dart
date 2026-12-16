import 'package:flutter_test/flutter_test.dart';
import 'package:tekkid_core/tekkid_core.dart';
import 'package:tekkid_growth/tekkid_growth.dart';

void main() {
  group('PopupQueueManager', () {
    test('drains popups sequentially by descending priority and respects max limit',
        () async {
      final order = <String>[];
      final queue = PopupQueueManager(maxPopupsPerDrain: 2);

      queue.enqueue(
        PopupRequest(
          id: 'rate_us',
          priority: 40,
          show: () async => order.add('rate_us'),
        ),
      );
      queue.enqueue(
        PopupRequest(
          id: 'level_up',
          priority: 100,
          show: () async => order.add('level_up'),
        ),
      );
      queue.enqueue(
        PopupRequest(
          id: 'skipped',
          priority: 90,
          canShow: () => false,
          show: () async => order.add('skipped'),
        ),
      );
      queue.enqueue(
        PopupRequest(
          id: 'daily_reward',
          priority: 80,
          show: () async => order.add('daily_reward'),
        ),
      );

      final shown = await queue.drain();
      expect(shown, 2);
      expect(order, ['level_up', 'daily_reward']);
      expect(queue.pendingCount, 1);
    });

    test('defers drain during active flow lock and preserves queue without consuming suppression',
        () async {
      final order = <String>[];
      var gateOpen = true;
      final queue = PopupQueueManager(
        maxPopupsPerDrain: 1,
        canPresent: () => gateOpen,
      );

      queue.enqueue(
        PopupRequest(
          id: 'event_start',
          priority: 60,
          tags: const {'activity', 'announcement'},
          stopDrainAfterShow: true,
          show: () async => order.add('event_start'),
        ),
      );
      queue.enqueue(
        PopupRequest(
          id: 'weekly_report',
          priority: 50,
          tags: const {'announcement'},
          stopDrainAfterShow: true,
          show: () async => order.add('weekly_report'),
        ),
      );
      queue.suppressTagOnce('activity');
      queue.beginFlow('victory');

      // Deferred by victory flow: nothing shown, queue & suppression preserved.
      expect(await queue.drain(), 0);
      expect(order, isEmpty);
      expect(queue.pendingCount, 2);
      expect(queue.isTagSuppressed('activity'), isTrue);

      // End victory flow but close presentation gate -> still deferred.
      queue.endFlow('victory');
      gateOpen = false;
      expect(await queue.drain(), 0);
      expect(order, isEmpty);
      expect(queue.pendingCount, 2);
      expect(queue.isTagSuppressed('activity'), isTrue);

      // Re-open gate -> suppressTagOnce('activity') skips event_start & shows weekly_report.
      gateOpen = true;
      expect(await queue.drain(), 1);
      expect(order, ['weekly_report']);
      expect(queue.isTagSuppressed('activity'), isFalse);
      expect(queue.shownThisSession, contains('weekly_report'));
      expect(queue.shownThisSession, isNot(contains('event_start')));
    });

    test('runExclusiveFlow always releases lock even on exception', () async {
      final queue = PopupQueueManager();
      await expectLater(
        queue.runExclusiveFlow('victory', () async {
          expect(queue.hasActiveFlow, isTrue);
          throw StateError('boom');
        }),
        throwsStateError,
      );
      expect(queue.hasActiveFlow, isFalse);
      expect(queue.activeFlows, isEmpty);
    });

    test('stopDrainAfterShow halts current drain leaving lower-priority items deferred',
        () async {
      final shownOrder = <String>[];
      final queue = PopupQueueManager(maxPopupsPerDrain: 5);

      queue.enqueue(
        PopupRequest(
          id: 'event_start',
          priority: 60,
          stopDrainAfterShow: true,
          show: () async => shownOrder.add('event_start'),
        ),
      );
      queue.enqueue(
        PopupRequest(
          id: 'weekly_report',
          priority: 50,
          stopDrainAfterShow: true,
          show: () async => shownOrder.add('weekly_report'),
        ),
      );

      expect(await queue.drain(), 1);
      expect(shownOrder, ['event_start']);
      expect(queue.pendingCount, 1);

      expect(await queue.drain(), 1);
      expect(shownOrder, ['event_start', 'weekly_report']);
      expect(queue.pendingCount, 0);
    });

    test('clearPresentationGate only clears matching gate identity and replaceExisting updates request',
        () async {
      bool gateA() => true;
      bool gateB() => false;

      final queue = PopupQueueManager(canPresent: gateA);
      // Clearing stale gateA after gateB replaced it must NOT clear gateB.
      queue.setPresentationGate(gateB);
      queue.clearPresentationGate(gateA);
      var shownCount = 0;
      queue.enqueue(
        PopupRequest(
          id: 'p1',
          priority: 10,
          show: () async => shownCount++,
        ),
      );
      expect(await queue.drain(), 0);
      expect(shownCount, 0);

      // Replacing existing request updates its callback & priority.
      queue.setPresentationGate(gateA);
      final order = <String>[];
      queue.enqueue(
        PopupRequest(
          id: 'p1',
          priority: 80,
          show: () async => order.add('replaced_p1'),
        ),
        replaceExisting: true,
      );
      expect(await queue.drain(), 1);
      expect(order, ['replaced_p1']);

      queue.forgetShown('p1');
      expect(queue.shownThisSession, isNot(contains('p1')));
      queue.beginFlow('x');
      queue.suppressTagOnce('y');
      queue.resetSession();
      expect(queue.hasActiveFlow, isFalse);
      expect(queue.suppressedTagsOnce, isEmpty);
      expect(queue.pendingCount, 0);
    });
  });

  group('CampaignReminderManager', () {
    test('enforces daily cap, campaign cap, entered-today suppression, cooldown, migration & persistence',
        () async {
      // Use local-timezone mid-day times so todayLocalKey advances per day cleanly.
      var now = DateTime(2026, 12, 16, 10, 0);
      final kv = InMemoryKeyValueStore();
      final mgr = CampaignReminderManager(
        kvStore: kv,
        policy: const CampaignReminderPolicy(
          maxShowsPerCampaign: 3,
          maxOncePerDay: true,
          suppressIfEnteredToday: true,
        ),
        nowProvider: () => now,
      );

      const id = 'puz_winter_wonder_2026';
      expect(mgr.shouldShow(id, isActive: false), isFalse);
      expect(mgr.shouldShow(id, isCompleted: true), isFalse);
      expect(mgr.shouldShow(''), isFalse);
      expect(mgr.shouldShow(id), isTrue);

      // Day 1: show #1 -> suppressed for remainder of Day 1
      await mgr.markShown(id);
      expect(mgr.shownCount(id), 1);
      expect(mgr.hasShown(id), isTrue);
      expect(mgr.hasShownToday(id), isTrue);
      expect(mgr.shouldShow(id), isFalse);

      // Day 2: eligible again -> show #2
      now = DateTime(2026, 12, 17, 9, 0);
      expect(mgr.hasShownToday(id), isFalse);
      expect(mgr.shouldShow(id), isTrue);
      await mgr.markShown(id);
      expect(mgr.shownCount(id), 2);
      expect(mgr.shouldShow(id), isFalse);

      // Day 3: user enters manually -> suppresses today WITHOUT incrementing shownCount
      now = DateTime(2026, 12, 18, 8, 0);
      expect(mgr.shouldShow(id), isTrue);
      await mgr.markEntered(id);
      expect(mgr.hasEnteredToday(id), isTrue);
      expect(mgr.shownCount(id), 2);
      expect(mgr.shouldShow(id), isFalse);

      // Day 4: eligible for show #3 -> once shown 3 times, exhausted for this campaign
      now = DateTime(2026, 12, 19, 11, 0);
      expect(mgr.hasEnteredToday(id), isFalse);
      expect(mgr.shouldShow(id), isTrue);
      await mgr.markShown(id);
      expect(mgr.shownCount(id), 3);

      now = DateTime(2026, 12, 20, 11, 0);
      expect(mgr.shouldShow(id), isFalse);

      // Fresh instance backed by same KeyValueStore reads persisted state.
      final reloaded = CampaignReminderManager(
        kvStore: kv,
        nowProvider: () => now,
      );
      expect(reloaded.shownCount(id), 3);
      expect(reloaded.shouldShow(id), isFalse);
      expect(reloaded.shouldShow('puz_next_season'), isTrue);

      // Legacy migration sets shownCount=1 only for unmigrated IDs.
      await reloaded.migrateLegacyShownIds([id, 'legacy_season']);
      expect(reloaded.shownCount(id), 3);
      expect(reloaded.shownCount('legacy_season'), 1);

      // Reset single campaign vs resetAll
      await reloaded.resetCampaign(id);
      expect(reloaded.shouldShow(id), isTrue);
      expect(reloaded.shownCount('legacy_season'), 1);
      await reloaded.resetAll();
      expect(reloaded.shownCount('legacy_season'), 0);
    });

    test('enforces minCooldown when configured', () async {
      var now = DateTime.utc(2026, 12, 16, 10, 0);
      final kv = InMemoryKeyValueStore();
      final mgr = CampaignReminderManager(
        kvStore: kv,
        policy: const CampaignReminderPolicy(
          maxShowsPerCampaign: 5,
          maxOncePerDay: false,
          minCooldown: Duration(hours: 6),
        ),
        nowProvider: () => now,
      );

      await mgr.markShown('ev');
      now = now.add(const Duration(hours: 5));
      expect(mgr.shouldShow('ev'), isFalse);
      now = now.add(const Duration(hours: 2));
      expect(mgr.shouldShow('ev'), isTrue);
    });
  });

  group('SmartRatingManager', () {
    test('enforces win/streak thresholds, cooldown, and rated flag', () async {
      var now = DateTime.utc(2026, 12, 1, 12, 0);
      final kv = InMemoryKeyValueStore();
      final rating = SmartRatingManager(
        kvStore: kv,
        nowProvider: () => now,
      );

      expect(rating.shouldPrompt(totalWins: 2, currentStreak: 2), isFalse);
      expect(rating.shouldPrompt(totalWins: 3, currentStreak: 1), isFalse);
      expect(rating.shouldPrompt(totalWins: 3, currentStreak: 2), isTrue);

      await rating.markPromptShown();
      expect(rating.shouldPrompt(totalWins: 5, currentStreak: 3), isFalse);

      now = now.add(const Duration(days: 15));
      expect(rating.shouldPrompt(totalWins: 5, currentStreak: 3), isTrue);

      await rating.markRated();
      expect(rating.shouldPrompt(totalWins: 10, currentStreak: 5), isFalse);
    });
  });
}
