import 'dart:async';
import 'package:meta/meta.dart';
import '../logging/tek_kid_logger.dart';

/// Privacy consent state (GDPR / EEA UMP / iOS ATT).
enum ConsentStatus {
  unknown,
  notRequired,
  required,
  obtained,
  denied,
}

/// Snapshot of current privacy consent decisions.
@immutable
class ConsentSnapshot {
  final ConsentStatus status;
  final bool canRequestAds;
  final bool canCollectAnalytics;
  final bool privacyOptionsRequired;

  const ConsentSnapshot({
    required this.status,
    required this.canRequestAds,
    required this.canCollectAnalytics,
    this.privacyOptionsRequired = false,
  });

  static const unknown = ConsentSnapshot(
    status: ConsentStatus.unknown,
    canRequestAds: false,
    canCollectAnalytics: false,
  );

  static const grantedByDefault = ConsentSnapshot(
    status: ConsentStatus.notRequired,
    canRequestAds: true,
    canCollectAnalytics: true,
  );
}

/// Platform adapter port for consent SDKs (e.g. Google UMP on Android/iOS).
abstract class ConsentPort {
  Future<ConsentSnapshot> gatherConsent();
  Future<ConsentSnapshot> showPrivacyOptionsForm();
}

/// Default no-op consent port for platforms/regions without UMP or unit tests.
class NoOpConsentPort implements ConsentPort {
  final ConsentSnapshot snapshot;

  const NoOpConsentPort({
    this.snapshot = ConsentSnapshot.grantedByDefault,
  });

  @override
  Future<ConsentSnapshot> gatherConsent() async => snapshot;

  @override
  Future<ConsentSnapshot> showPrivacyOptionsForm() async => snapshot;
}

/// Coordinates user privacy consent before Ads and Analytics initialization.
class ConsentCoordinator {
  final ConsentPort _port;
  final TekKidLogger? _logger;
  final StreamController<ConsentSnapshot> _controller =
      StreamController<ConsentSnapshot>.broadcast();

  ConsentSnapshot _current = ConsentSnapshot.unknown;
  bool _initialized = false;

  ConsentCoordinator({
    ConsentPort? port,
    TekKidLogger? logger,
  })  : _port = port ?? const NoOpConsentPort(),
        _logger = logger;

  ConsentSnapshot get current => _current;
  bool get isInitialized => _initialized;
  bool get canRequestAds => _current.canRequestAds;
  bool get canCollectAnalytics => _current.canCollectAnalytics;
  Stream<ConsentSnapshot> get updates => _controller.stream;

  Future<ConsentSnapshot> ensureConsent() async {
    try {
      final result = await _port.gatherConsent();
      _current = result;
      _initialized = true;
      if (!_controller.isClosed) {
        _controller.add(result);
      }
      _logger?.info(
        'Consent',
        'Consent resolved: status=${result.status.name} ads=${result.canRequestAds} analytics=${result.canCollectAnalytics}',
      );
      return result;
    } catch (e, st) {
      _logger?.warning(
        'Consent',
        'Consent check failed; keeping conservative defaults',
        error: e,
        stackTrace: st,
      );
      _initialized = true;
      return _current;
    }
  }

  Future<ConsentSnapshot> openPrivacyOptions() async {
    final result = await _port.showPrivacyOptionsForm();
    _current = result;
    if (!_controller.isClosed) {
      _controller.add(result);
    }
    return result;
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}
