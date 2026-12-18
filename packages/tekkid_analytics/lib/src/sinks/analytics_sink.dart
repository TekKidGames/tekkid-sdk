import 'dart:async';
import 'dart:collection';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/analytics_event.dart';

/// Pluggable destination for analytics events (Firebase, AppsFlyer, QA feed, custom).
abstract class AnalyticsSink {
  String get id;

  Future<void> logEvent(TekKidAnalyticsEvent event);

  Future<void> setUserProperty(String name, String? value);

  Future<void> setUserId(String? userId);

  Future<void> setCollectionEnabled(bool enabled);
}

/// Ring-buffered in-memory sink used by QA overlays and unit tests.
class DebugAnalyticsSink implements AnalyticsSink {
  final int maxEvents;
  final ListQueue<TekKidAnalyticsEvent> _events =
      ListQueue<TekKidAnalyticsEvent>();
  final Map<String, String?> _userProperties = <String, String?>{};
  final StreamController<TekKidAnalyticsEvent> _controller =
      StreamController<TekKidAnalyticsEvent>.broadcast();

  String? _userId;
  bool _collectionEnabled = true;

  DebugAnalyticsSink({this.maxEvents = 200});

  @override
  String get id => 'debug';

  Stream<TekKidAnalyticsEvent> get stream => _controller.stream;

  List<TekKidAnalyticsEvent> get events =>
      List<TekKidAnalyticsEvent>.unmodifiable(_events);

  Map<String, String?> get userProperties =>
      Map<String, String?>.unmodifiable(_userProperties);

  String? get userId => _userId;
  bool get collectionEnabled => _collectionEnabled;

  @override
  Future<void> logEvent(TekKidAnalyticsEvent event) async {
    if (!_collectionEnabled) return;
    if (maxEvents > 0) {
      while (_events.length >= maxEvents) {
        _events.removeFirst();
      }
      _events.addLast(event);
    }
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  @override
  Future<void> setUserProperty(String name, String? value) async {
    if (value == null) {
      _userProperties.remove(name);
    } else {
      _userProperties[name] = value;
    }
  }

  @override
  Future<void> setUserId(String? userId) async {
    _userId = userId;
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    _collectionEnabled = enabled;
  }

  void clear() {
    _events.clear();
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Production sink backed by `firebase_analytics`.
///
/// Safely degrades to a no-op if Firebase has not been initialized yet.
class FirebaseAnalyticsSink implements AnalyticsSink {
  final FirebaseAnalytics? _injected;

  FirebaseAnalyticsSink({FirebaseAnalytics? analytics}) : _injected = analytics;

  @override
  String get id => 'firebase_analytics';

  FirebaseAnalytics? get _client {
    if (_injected != null) return _injected;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAnalytics.instance;
  }

  /// Sanitizes parameter maps to Firebase Analytics supported value types
  /// (`String` and `num`, converting booleans to 1/0).
  static Map<String, Object> sanitizeParameters(Map<String, Object> input) {
    final result = <String, Object>{};
    for (final entry in input.entries) {
      final key = entry.key.length > 40
          ? entry.key.substring(0, 40)
          : entry.key;
      final value = entry.value;
      if (value is String) {
        result[key] = value.length > 100 ? value.substring(0, 100) : value;
      } else if (value is num) {
        result[key] = value;
      } else if (value is bool) {
        result[key] = value ? 1 : 0;
      } else {
        final str = value.toString();
        result[key] = str.length > 100 ? str.substring(0, 100) : str;
      }
    }
    return result;
  }

  @override
  Future<void> logEvent(TekKidAnalyticsEvent event) async {
    final client = _client;
    if (client == null) return;
    await client.logEvent(
      name: event.name,
      parameters: sanitizeParameters(event.parameters),
    );
  }

  @override
  Future<void> setUserProperty(String name, String? value) async {
    final client = _client;
    if (client == null) return;
    await client.setUserProperty(name: name, value: value);
  }

  @override
  Future<void> setUserId(String? userId) async {
    final client = _client;
    if (client == null) return;
    await client.setUserId(id: userId);
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    final client = _client;
    if (client == null) return;
    await client.setAnalyticsCollectionEnabled(enabled);
  }
}
