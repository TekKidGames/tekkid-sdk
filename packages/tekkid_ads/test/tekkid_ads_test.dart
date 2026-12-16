import 'package:flutter_test/flutter_test.dart';
import 'package:tekkid_ads/tekkid_ads.dart';
import 'package:tekkid_analytics/tekkid_analytics.dart';

void main() {
  group('FullscreenAdCoordinator', () {
    test('enforces FTUE, cooldown, deals cadence, and No-Ads gating', () async {
      var now = DateTime.utc(2026, 12, 15, 10, 0, 0);
      var wins = 1;
      var noAds = false;
      final provider = MockAdProvider();
      final debugSink = DebugAnalyticsSink();
      final analytics = AnalyticsHub(sinks: [debugSink]);

      final coord = FullscreenAdCoordinator(
        provider: provider,
        policy: const AdsPolicyConfig(
          minWinsBeforeInterstitial: 3,
          minSessionBeforeInterstitial: Duration(seconds: 60),
          interstitialCooldown: Duration(seconds: 120),
          dealsPerInterstitial: 2,
          appOpenCooldown: Duration(minutes: 5),
          appOpenMinBackgroundDuration: Duration(seconds: 20),
        ),
        isNoAds: () => noAds,
        getCompletedGames: () => wins,
        nowProvider: () => now,
        analytics: analytics,
      );

      // Blocked by FTUE wins < 3.
      expect(await coord.maybeShowInterstitial(placement: 'new_deal'), isFalse);

      wins = 5;
      // Blocked by min session duration (< 60s).
      expect(await coord.maybeShowInterstitial(placement: 'new_deal'), isFalse);

      now = now.add(const Duration(seconds: 70));
      // Deals counter already >= 2, should show now.
      expect(await coord.maybeShowInterstitial(placement: 'new_deal'), isTrue);
      expect(provider.shownLog, ['interstitial:new_deal']);

      // Blocked by cooldown & deals cadence.
      expect(await coord.maybeShowInterstitial(placement: 'new_deal'), isFalse);

      // App Open requires background >= 20s.
      expect(
        await coord.maybeShowAppOpen(
          backgroundDuration: const Duration(seconds: 5),
        ),
        isFalse,
      );
      expect(
        await coord.maybeShowAppOpen(
          backgroundDuration: const Duration(seconds: 30),
        ),
        isTrue,
      );

      // No-Ads blocks interstitial & App Open, but allows opt-in rewarded.
      noAds = true;
      now = now.add(const Duration(minutes: 10));
      expect(
        await coord.maybeShowAppOpen(
          backgroundDuration: const Duration(seconds: 30),
        ),
        isFalse,
      );
      expect(await coord.showRewarded(placement: 'hint'), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(
        debugSink.events
            .where((e) => e.name == TekKidStandardEvents.adImpression)
            .length,
        3,
      );
      expect(
        debugSink.events
            .where((e) => e.name == TekKidStandardEvents.adRewarded)
            .length,
        1,
      );
      await debugSink.dispose();
    });
  });
}
