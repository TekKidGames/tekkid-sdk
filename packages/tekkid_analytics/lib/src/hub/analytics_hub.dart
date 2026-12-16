import 'dart:async';
import 'package:tekkid_core/tekkid_core.dart';
import '../models/analytics_event.dart';
import '../sinks/analytics_sink.dart';

/// Multi-sink analytics dispatcher with super properties and consent gating.
class AnalyticsHub {
  final List<AnalyticsSink> _sinks;
  final TekKidLogger? _logger;
  final DateTime Function() _now;
  final Map<String, Object> _superProperties = <String, Object>{};

  bool _collectionEnabled = true;

  AnalyticsHub({
    required List<AnalyticsSink> sinks,
    TekKidLogger? logger,
    DateTime Function()? nowProvider,
    bool collectionEnabled = true,
  })  : _sinks = List<AnalyticsSink>.from(sinks),
        _logger = logger,
        _now = nowProvider ?? DateTime.now,
        _collectionEnabled = collectionEnabled;

  bool get collectionEnabled => _collectionEnabled;

  List<AnalyticsSink> get sinks => List<AnalyticsSink>.unmodifiable(_sinks);

  Map<String, Object> get superProperties =>
      Map<String, Object>.unmodifiable(_superProperties);

  void addSink(AnalyticsSink sink) {
    if (_sinks.any((s) => s.id == sink.id)) return;
    _sinks.add(sink);
    unawaited(sink.setCollectionEnabled(_collectionEnabled));
  }

  /// Sets a super property automatically merged into every logged event.
  void setSuperProperty(String key, Object? value) {
    if (value == null) {
      _superProperties.remove(key);
    } else {
      _superProperties[key] = value;
    }
  }

  void setSuperProperties(Map<String, Object?> properties) {
    for (final entry in properties.entries) {
      setSuperProperty(entry.key, entry.value);
    }
  }

  /// Enables or disables analytics collection across all sinks (e.g. from UMP consent).
  Future<void> setCollectionEnabled(bool enabled) async {
    _collectionEnabled = enabled;
    for (final sink in _sinks) {
      try {
        await sink.setCollectionEnabled(enabled);
      } catch (e, st) {
        _logger?.warning(
          'Analytics',
          'Sink "${sink.id}" failed setCollectionEnabled($enabled)',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> setUserId(String? userId) async {
    for (final sink in _sinks) {
      try {
        await sink.setUserId(userId);
      } catch (e, st) {
        _logger?.warning(
          'Analytics',
          'Sink "${sink.id}" failed setUserId',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> setUserProperty(String name, String? value) async {
    for (final sink in _sinks) {
      try {
        await sink.setUserProperty(name, value);
      } catch (e, st) {
        _logger?.warning(
          'Analytics',
          'Sink "${sink.id}" failed setUserProperty($name)',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// Dispatches an event to all registered sinks if collection is enabled.
  Future<void> logEvent(
    String name, {
    Map<String, Object?> parameters = const <String, Object?>{},
  }) async {
    if (!_collectionEnabled) return;

    final merged = <String, Object>{
      ..._superProperties,
    };
    for (final entry in parameters.entries) {
      final value = entry.value;
      if (value != null) {
        merged[entry.key] = value;
      }
    }

    final event = TekKidAnalyticsEvent(
      name: name,
      parameters: merged,
      timestamp: _now(),
    );

    _logger?.debug('Analytics', 'event=$name params=$merged');

    for (final sink in _sinks) {
      try {
        await sink.logEvent(event);
      } catch (e, st) {
        _logger?.warning(
          'Analytics',
          'Sink "${sink.id}" failed logEvent($name)',
          error: e,
          stackTrace: st,
        );
      }
    }
  }
}
