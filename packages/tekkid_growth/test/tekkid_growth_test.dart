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
