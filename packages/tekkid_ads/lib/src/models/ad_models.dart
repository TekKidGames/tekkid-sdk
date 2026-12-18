import 'package:meta/meta.dart';

/// Supported ad formats across mediation providers.
enum TekKidAdFormat { banner, interstitial, rewarded, appOpen }

/// Revenue and impression payload emitted when an ad displays.
@immutable
class AdImpressionEvent {
  final TekKidAdFormat format;
  final String placement;
  final String adNetwork;
  final double revenueMicros;
  final String currencyCode;

  const AdImpressionEvent({
    required this.format,
    required this.placement,
    this.adNetwork = 'admob',
    this.revenueMicros = 0,
    this.currencyCode = 'USD',
  });
}

/// Remote-configurable ad capping and FTUE protection policy.
@immutable
class AdsPolicyConfig {
  final bool adsEnabled;
  final bool bannerEnabled;
  final bool interstitialEnabled;
  final bool rewardedEnabled;
  final bool appOpenEnabled;
  final int minWinsBeforeInterstitial;
  final Duration minSessionBeforeInterstitial;
  final Duration interstitialCooldown;
  final int dealsPerInterstitial;
  final Duration appOpenCooldown;
  final Duration appOpenMinBackgroundDuration;

  const AdsPolicyConfig({
    this.adsEnabled = true,
    this.bannerEnabled = true,
    this.interstitialEnabled = true,
    this.rewardedEnabled = true,
    this.appOpenEnabled = true,
    this.minWinsBeforeInterstitial = 3,
    this.minSessionBeforeInterstitial = const Duration(seconds: 90),
    this.interstitialCooldown = const Duration(seconds: 120),
    this.dealsPerInterstitial = 2,
    this.appOpenCooldown = const Duration(minutes: 5),
    this.appOpenMinBackgroundDuration = const Duration(seconds: 20),
  });
}

/// Pluggable ad provider port (AdMob, AppLovin MAX, LevelPlay, or Mock).
abstract class AdProviderPort {
  String get providerId;
  bool get isSupportedPlatform;

  Future<void> initialize();
  Future<bool> showInterstitial({required String placement});
  Future<bool> showRewarded({required String placement});
  Future<bool> showAppOpen({required String placement});
  Future<void> dispose();
}

/// Deterministic mock ad provider for QA overlays, Web preview, and unit tests.
class MockAdProvider implements AdProviderPort {
  final Duration simulatedDelay;
  final bool rewardedSucceeds;
  final bool interstitialSucceeds;
  final bool appOpenSucceeds;
  final List<String> shownLog = <String>[];

  MockAdProvider({
    this.simulatedDelay = Duration.zero,
    this.rewardedSucceeds = true,
    this.interstitialSucceeds = true,
    this.appOpenSucceeds = true,
  });

  @override
  String get providerId => 'mock';

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> showInterstitial({required String placement}) async {
    if (simulatedDelay > Duration.zero) {
      await Future<void>.delayed(simulatedDelay);
    }
    shownLog.add('interstitial:$placement');
    return interstitialSucceeds;
  }

  @override
  Future<bool> showRewarded({required String placement}) async {
    if (simulatedDelay > Duration.zero) {
      await Future<void>.delayed(simulatedDelay);
    }
    shownLog.add('rewarded:$placement');
    return rewardedSucceeds;
  }

  @override
  Future<bool> showAppOpen({required String placement}) async {
    if (simulatedDelay > Duration.zero) {
      await Future<void>.delayed(simulatedDelay);
    }
    shownLog.add('app_open:$placement');
    return appOpenSucceeds;
  }

  @override
  Future<void> dispose() async {}
}
