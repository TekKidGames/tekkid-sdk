import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:tekkid_core/tekkid_core.dart';

/// Abstraction over a remote key-value configuration backend.
abstract class RemoteConfigBackend {
  Future<bool> fetchAndActivate({Duration minimumFetchInterval});
  String? getString(String key);
  bool? getBool(String key);
  int? getInt(String key);
  double? getDouble(String key);
  Map<String, Object?> getAll();
}

/// Production backend wrapping `firebase_remote_config`.
class FirebaseRemoteConfigBackend implements RemoteConfigBackend {
  final FirebaseRemoteConfig? _injected;

  FirebaseRemoteConfigBackend({FirebaseRemoteConfig? instance})
      : _injected = instance;

  FirebaseRemoteConfig? get _client {
    if (_injected != null) return _injected;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseRemoteConfig.instance;
  }

  @override
  Future<bool> fetchAndActivate({
    Duration minimumFetchInterval = const Duration(minutes: 15),
  }) async {
    final client = _client;
    if (client == null) return false;
    await client.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: minimumFetchInterval,
      ),
    );
    return client.fetchAndActivate();
  }

  @override
  String? getString(String key) {
    final client = _client;
    if (client == null) return null;
    final val = client.getString(key);
    return val.isEmpty ? null : val;
  }

  @override
  bool? getBool(String key) => _client?.getBool(key);

  @override
  int? getInt(String key) => _client?.getInt(key);

  @override
  double? getDouble(String key) => _client?.getDouble(key);

  @override
  Map<String, Object?> getAll() {
    final client = _client;
    if (client == null) return const {};
    return {
      for (final e in client.getAll().entries) e.key: e.value.asString(),
    };
  }
}

/// In-memory [RemoteConfigBackend] for unit tests and offline previews.
class InMemoryRemoteConfigBackend implements RemoteConfigBackend {
  final Map<String, Object?> values;

  InMemoryRemoteConfigBackend([Map<String, Object?>? initial])
      : values = Map<String, Object?>.from(initial ?? const {});

  @override
  Future<bool> fetchAndActivate({
    Duration minimumFetchInterval = Duration.zero,
  }) async =>
      true;

  @override
  String? getString(String key) => values[key]?.toString();

  @override
  bool? getBool(String key) {
    final v = values[key];
    if (v is bool) return v;
    if (v is String) return v.toLowerCase() == 'true';
    return null;
  }

  @override
  int? getInt(String key) {
    final v = values[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  @override
  double? getDouble(String key) {
    final v = values[key];
    if (v is double) return v;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  @override
  Map<String, Object?> getAll() => Map<String, Object?>.unmodifiable(values);
}

/// Unified Remote Config manager with typed defaults and persisted local QA
/// overrides (override > remote > default).
class RemoteConfigManager {
  static const _overrideNamespace = 'rc_overrides';

  final RemoteConfigBackend _backend;
  final KeyValueStore _kv;
  final TekKidLogger? _logger;
  final Map<String, Object?> _defaults;

  RemoteConfigManager({
    RemoteConfigBackend? backend,
    required KeyValueStore kvStore,
    Map<String, Object?> defaults = const {},
    TekKidLogger? logger,
  })  : _backend = backend ?? FirebaseRemoteConfigBackend(),
        _kv = kvStore,
        _defaults = Map<String, Object?>.from(defaults),
        _logger = logger;

  Future<bool> refresh({
    Duration minimumFetchInterval = const Duration(minutes: 15),
  }) async {
    try {
      final updated = await _backend.fetchAndActivate(
        minimumFetchInterval: minimumFetchInterval,
      );
      _logger?.info('RemoteConfig', 'Refreshed updated=$updated');
      return updated;
    } catch (e, st) {
      _logger?.warning(
        'RemoteConfig',
        'Fetch failed; keeping cached/default values',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  Future<void> setLocalOverride(String key, String? rawValue) async {
    if (rawValue == null) {
      await _kv.remove(key, namespace: _overrideNamespace);
    } else {
      await _kv.setString(key, rawValue, namespace: _overrideNamespace);
    }
  }

  Future<void> clearLocalOverrides() => _kv.clearNamespace(_overrideNamespace);

  Map<String, Object?> get localOverrides =>
      _kv.dumpNamespace(_overrideNamespace);

  String getString(String key, {String fallback = ''}) {
    final ov = _kv.getString(key, namespace: _overrideNamespace);
    if (ov != null) return ov;
    return _backend.getString(key) ?? (_defaults[key]?.toString() ?? fallback);
  }

  bool getBool(String key, {bool fallback = false}) {
    final ov = _kv.getString(key, namespace: _overrideNamespace);
    if (ov != null) return ov.toLowerCase() == 'true' || ov == '1';
    return _backend.getBool(key) ?? (_defaults[key] as bool? ?? fallback);
  }

  int getInt(String key, {int fallback = 0}) {
    final ov = _kv.getString(key, namespace: _overrideNamespace);
    if (ov != null) return int.tryParse(ov) ?? fallback;
    return _backend.getInt(key) ?? (_defaults[key] as int? ?? fallback);
  }

  Map<String, dynamic>? getJsonMap(String key) {
    final raw = getString(key);
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> snapshotAll() {
    final merged = <String, Object?>{
      ..._defaults,
      ..._backend.getAll(),
      ...localOverrides,
    };
    return merged;
  }
}
