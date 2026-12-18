import 'package:shared_preferences/shared_preferences.dart';

/// Namespaced key-value storage contract shared by TekKid SDK packages.
abstract class KeyValueStore {
  String? getString(String key, {String namespace = 'default'});
  Future<void> setString(
    String key,
    String value, {
    String namespace = 'default',
  });

  int? getInt(String key, {String namespace = 'default'});
  Future<void> setInt(String key, int value, {String namespace = 'default'});

  bool? getBool(String key, {String namespace = 'default'});
  Future<void> setBool(String key, bool value, {String namespace = 'default'});

  double? getDouble(String key, {String namespace = 'default'});
  Future<void> setDouble(
    String key,
    double value, {
    String namespace = 'default',
  });

  List<String>? getStringList(String key, {String namespace = 'default'});
  Future<void> setStringList(
    String key,
    List<String> value, {
    String namespace = 'default',
  });

  Future<void> remove(String key, {String namespace = 'default'});

  /// Removes every key belonging to [namespace].
  Future<void> clearNamespace(String namespace);

  /// Returns a snapshot of all keys and values in [namespace] (for QA tools).
  Map<String, Object?> dumpNamespace(String namespace);
}

String _scopedKey(String namespace, String key) => 'tekkid.$namespace.$key';

/// Production [KeyValueStore] backed by [SharedPreferences].
class SharedPreferencesKeyValueStore implements KeyValueStore {
  final SharedPreferences _prefs;

  SharedPreferencesKeyValueStore(this._prefs);

  static Future<SharedPreferencesKeyValueStore> open() async {
    final prefs = await SharedPreferences.getInstance();
    return SharedPreferencesKeyValueStore(prefs);
  }

  @override
  String? getString(String key, {String namespace = 'default'}) =>
      _prefs.getString(_scopedKey(namespace, key));

  @override
  Future<void> setString(
    String key,
    String value, {
    String namespace = 'default',
  }) async {
    await _prefs.setString(_scopedKey(namespace, key), value);
  }

  @override
  int? getInt(String key, {String namespace = 'default'}) =>
      _prefs.getInt(_scopedKey(namespace, key));

  @override
  Future<void> setInt(
    String key,
    int value, {
    String namespace = 'default',
  }) async {
    await _prefs.setInt(_scopedKey(namespace, key), value);
  }

  @override
  bool? getBool(String key, {String namespace = 'default'}) =>
      _prefs.getBool(_scopedKey(namespace, key));

  @override
  Future<void> setBool(
    String key,
    bool value, {
    String namespace = 'default',
  }) async {
    await _prefs.setBool(_scopedKey(namespace, key), value);
  }

  @override
  double? getDouble(String key, {String namespace = 'default'}) =>
      _prefs.getDouble(_scopedKey(namespace, key));

  @override
  Future<void> setDouble(
    String key,
    double value, {
    String namespace = 'default',
  }) async {
    await _prefs.setDouble(_scopedKey(namespace, key), value);
  }

  @override
  List<String>? getStringList(String key, {String namespace = 'default'}) =>
      _prefs.getStringList(_scopedKey(namespace, key));

  @override
  Future<void> setStringList(
    String key,
    List<String> value, {
    String namespace = 'default',
  }) async {
    await _prefs.setStringList(_scopedKey(namespace, key), value);
  }

  @override
  Future<void> remove(String key, {String namespace = 'default'}) async {
    await _prefs.remove(_scopedKey(namespace, key));
  }

  @override
  Future<void> clearNamespace(String namespace) async {
    final prefix = 'tekkid.$namespace.';
    final keys = _prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    for (final k in keys) {
      await _prefs.remove(k);
    }
  }

  @override
  Map<String, Object?> dumpNamespace(String namespace) {
    final prefix = 'tekkid.$namespace.';
    final result = <String, Object?>{};
    for (final k in _prefs.getKeys()) {
      if (k.startsWith(prefix)) {
        result[k.substring(prefix.length)] = _prefs.get(k);
      }
    }
    return result;
  }
}

/// Fast in-memory [KeyValueStore] for unit tests and ephemeral sessions.
class InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, Object?> _data = <String, Object?>{};

  @override
  String? getString(String key, {String namespace = 'default'}) =>
      _data[_scopedKey(namespace, key)] as String?;

  @override
  Future<void> setString(
    String key,
    String value, {
    String namespace = 'default',
  }) async {
    _data[_scopedKey(namespace, key)] = value;
  }

  @override
  int? getInt(String key, {String namespace = 'default'}) =>
      _data[_scopedKey(namespace, key)] as int?;

  @override
  Future<void> setInt(
    String key,
    int value, {
    String namespace = 'default',
  }) async {
    _data[_scopedKey(namespace, key)] = value;
  }

  @override
  bool? getBool(String key, {String namespace = 'default'}) =>
      _data[_scopedKey(namespace, key)] as bool?;

  @override
  Future<void> setBool(
    String key,
    bool value, {
    String namespace = 'default',
  }) async {
    _data[_scopedKey(namespace, key)] = value;
  }

  @override
  double? getDouble(String key, {String namespace = 'default'}) =>
      _data[_scopedKey(namespace, key)] as double?;

  @override
  Future<void> setDouble(
    String key,
    double value, {
    String namespace = 'default',
  }) async {
    _data[_scopedKey(namespace, key)] = value;
  }

  @override
  List<String>? getStringList(String key, {String namespace = 'default'}) {
    final raw = _data[_scopedKey(namespace, key)] as List<String>?;
    return raw == null ? null : List<String>.from(raw);
  }

  @override
  Future<void> setStringList(
    String key,
    List<String> value, {
    String namespace = 'default',
  }) async {
    _data[_scopedKey(namespace, key)] = List<String>.from(value);
  }

  @override
  Future<void> remove(String key, {String namespace = 'default'}) async {
    _data.remove(_scopedKey(namespace, key));
  }

  @override
  Future<void> clearNamespace(String namespace) async {
    final prefix = 'tekkid.$namespace.';
    _data.removeWhere((k, _) => k.startsWith(prefix));
  }

  @override
  Map<String, Object?> dumpNamespace(String namespace) {
    final prefix = 'tekkid.$namespace.';
    final result = <String, Object?>{};
    for (final entry in _data.entries) {
      if (entry.key.startsWith(prefix)) {
        result[entry.key.substring(prefix.length)] = entry.value;
      }
    }
    return result;
  }
}
