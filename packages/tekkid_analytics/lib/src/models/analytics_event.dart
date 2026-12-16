import 'package:meta/meta.dart';

/// Standard cross-game analytics event names shared across TekKidGames titles.
abstract final class TekKidStandardEvents {
  static const String appOpen = 'tk_app_open';
  static const String gameStart = 'tk_game_start';
  static const String gameWin = 'tk_game_win';
  static const String gameLose = 'tk_game_lose';
  static const String levelUp = 'tk_level_up';
  static const String adImpression = 'tk_ad_impression';
  static const String adRewarded = 'tk_ad_rewarded';
  static const String iapPurchase = 'tk_iap_purchase';
  static const String iapRestore = 'tk_iap_restore';
  static const String eventProgress = 'tk_event_progress';
  static const String experimentExposure = 'tk_experiment_exposure';
  static const String screenView = 'tk_screen_view';
}

/// Immutable analytics event record emitted through [AnalyticsHub].
@immutable
class TekKidAnalyticsEvent {
  final String name;
  final Map<String, Object> parameters;
  final DateTime timestamp;

  const TekKidAnalyticsEvent({
    required this.name,
    required this.parameters,
    required this.timestamp,
  });
}
