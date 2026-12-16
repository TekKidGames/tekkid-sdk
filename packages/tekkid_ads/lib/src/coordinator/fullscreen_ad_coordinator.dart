import 'dart:async';
import 'package:tekkid_analytics/tekkid_analytics.dart';
import 'package:tekkid_core/tekkid_core.dart';
import '../models/ad_models.dart';

/// Coordinates fullscreen ads (Interstitial, Rewarded, App Open) with:
/// - mutual exclusion (never overlaps two fullscreen ads)
/// - No-Ads entitlement gating
/// - GDPR/UMP consent gating
/// - FTUE protection, frequency capping, and analytics impression logging
class FullscreenAdCoordinator {
  final AdProviderPort _provider;
  final bool Function() _isNoAds;
  final bool Function() _canRequestAds;
  final int Function() _getCompletedGames;
  final DateTime Function() _now;
  final AnalyticsHub? _analytics;
  final TekKidLogger? _logger;

  AdsPolicyConfig _policy;
  late final DateTime _sessionStartedAt = _now();
  DateTime? _lastInterstitialAt;
  DateTime? _lastAppOpenAt;
  int _dealsSinceLastInterstitial = 0;
  bool _isShowingFullscreen = false;

  FullscreenAdCoordinator({
    required AdProviderPort provider,
    AdsPolicyConfig policy = const AdsPolicyConfig(),
    bool Function()? isNoAds,
    bool Function()? canRequestAds,
    int Function()? getCompletedGames,
    DateTime Function()? nowProvider,
    AnalyticsHub? analytics,
    TekKidLogger? logger,
  })  : _provider = provider,
        _policy = policy,
        _isNoAds = isNoAds ?? (() => false),
        _canRequestAds = canRequestAds ?? (() => true),
        _getCompletedGames = getCompletedGames ?? (() => 0),
        _now = nowProvider ?? DateTime.now,
        _analytics = analytics,
        _logger = logger;

  AdsPolicyConfig get policy => _policy;
  bool get isShowingFullscreen => _isShowingFullscreen;

  void updatePolicy(AdsPolicyConfig policy) {
    _policy = policy;
  }

  /// Evaluates interstitial gating rules and shows an interstitial if eligible.
  Future<bool> maybeShowInterstitial({required String placement}) async {
    if (_isShowingFullscreen) return false;
    if (!_policy.adsEnabled || !_policy.interstitialEnabled) return false;
    if (_isNoAds() || !_canRequestAds()) return false;

    _dealsSinceLastInterstitial += 1;
    if (_getCompletedGames() < _policy.minWinsBeforeInterstitial) {
      return false;
    }

    final now = _now();
    if (now.difference(_sessionStartedAt) <
        _policy.minSessionBeforeInterstitial) {
      return false;
    }
    if (_dealsSinceLastInterstitial < _policy.dealsPerInterstitial) {
      return false;
    }
    if (_lastInterstitialAt != null &&
        now.difference(_lastInterstitialAt!) < _policy.interstitialCooldown) {
      return false;
    }

    return _runExclusive(() async {
      final shown = await _provider.showInterstitial(placement: placement);
      if (shown) {
        _lastInterstitialAt = _now();
        _dealsSinceLastInterstitial = 0;
        _logImpression(TekKidAdFormat.interstitial, placement);
      }
      return shown;
    });
  }

  /// Shows an opt-in rewarded ad (allowed even when user owns Remove Ads).
  Future<bool> showRewarded({required String placement}) async {
    if (_isShowingFullscreen) return false;
    if (!_policy.adsEnabled || !_policy.rewardedEnabled) return false;
    if (!_canRequestAds()) return false;

    return _runExclusive(() async {
      final earned = await _provider.showRewarded(placement: placement);
      if (earned) {
        _logImpression(TekKidAdFormat.rewarded, placement);
        unawaited(
          _analytics?.logEvent(
            TekKidStandardEvents.adRewarded,
            parameters: {
              'placement': placement,
              'provider': _provider.providerId,
            },
          ),
        );
      }
      return earned;
    });
  }

  /// Shows an App Open ad on foreground resume when cooldown & background
  /// duration thresholds are met.
  Future<bool> maybeShowAppOpen({
    required Duration backgroundDuration,
    String placement = 'app_resume',
  }) async {
    if (_isShowingFullscreen) return false;
    if (!_policy.adsEnabled || !_policy.appOpenEnabled) return false;
    if (_isNoAds() || !_canRequestAds()) return false;
    if (backgroundDuration < _policy.appOpenMinBackgroundDuration) return false;

    final now = _now();
    if (_lastAppOpenAt != null &&
        now.difference(_lastAppOpenAt!) < _policy.appOpenCooldown) {
      return false;
    }

    return _runExclusive(() async {
      final shown = await _provider.showAppOpen(placement: placement);
      if (shown) {
        _lastAppOpenAt = _now();
        _logImpression(TekKidAdFormat.appOpen, placement);
      }
      return shown;
    });
  }

  Future<bool> _runExclusive(Future<bool> Function() action) async {
    _isShowingFullscreen = true;
    try {
      return await action();
    } catch (e, st) {
      _logger?.warning(
        'Ads',
        'Fullscreen ad call failed',
        error: e,
        stackTrace: st,
      );
      return false;
    } finally {
      _isShowingFullscreen = false;
    }
  }

  void _logImpression(TekKidAdFormat format, String placement) {
    _logger?.info(
      'Ads',
      'Shown ${format.name} at placement=$placement provider=${_provider.providerId}',
    );
    unawaited(
      _analytics?.logEvent(
        TekKidStandardEvents.adImpression,
        parameters: {
          'format': format.name,
          'placement': placement,
          'provider': _provider.providerId,
        },
      ),
    );
  }
}
