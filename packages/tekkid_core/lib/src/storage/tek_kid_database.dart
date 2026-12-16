import 'package:meta/meta.dart';
import 'tek_kid_database_stub.dart'
    if (dart.library.io) 'tek_kid_database_io.dart' as impl;

/// A single structured JSON record persisted in [TekKidDatabase].
@immutable
class TekKidRecord {
  final String table;
  final String key;
  final Map<String, Object?> data;
  final int updatedAtMs;

  const TekKidRecord({
    required this.table,
    required this.key,
    required this.data,
    required this.updatedAtMs,
  });
}

/// Hybrid structured storage contract for TekKid SDK modules
/// (Inventory, Order Ledger, Analytics Queue, LiveOps).
///
/// Uses SQLite (`sqflite`) on Android/iOS for ACID durability and falls back to
/// an in-memory store on Web and unit tests.
abstract class TekKidDatabase {
  /// Opens the underlying database connection if needed.
  Future<void> open();

  /// Whether this instance is backed by persistent SQLite storage.
  bool get isPersistent;

  Future<void> putRecord(
    String table,
    String key,
    Map<String, Object?> data, {
    int? updatedAtMs,
  });

  Future<TekKidRecord?> getRecord(String table, String key);

  /// Returns records ordered by `updatedAtMs` descending.
  Future<List<TekKidRecord>> listRecords(
    String table, {
    int? limit,
  });

  Future<void> deleteRecord(String table, String key);

  Future<void> clearTable(String table);

  Future<void> close();
}

/// Creates the platform-appropriate [TekKidDatabase] instance.
///
/// On Android/iOS this returns a `sqflite`-backed store; on Web it returns
/// [InMemoryTekKidDatabase].
TekKidDatabase createDefaultTekKidDatabase({
  String dbName = 'tekkid_sdk.db',
}) =>
    impl.createPlatformTekKidDatabase(dbName: dbName);

/// Pure Dart in-memory [TekKidDatabase] used on Web and in unit tests.
class InMemoryTekKidDatabase implements TekKidDatabase {
  final Map<String, Map<String, TekKidRecord>> _tables = {};
  bool _opened = false;

  @override
  bool get isPersistent => false;

  @override
  Future<void> open() async {
    _opened = true;
  }

  void _ensureOpen() {
    if (!_opened) _opened = true;
  }

  @override
  Future<void> putRecord(
    String table,
    String key,
    Map<String, Object?> data, {
    int? updatedAtMs,
  }) async {
    _ensureOpen();
    final bucket = _tables.putIfAbsent(table, () => <String, TekKidRecord>{});
    bucket[key] = TekKidRecord(
      table: table,
      key: key,
      data: Map<String, Object?>.from(data),
      updatedAtMs: updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<TekKidRecord?> getRecord(String table, String key) async {
    _ensureOpen();
    return _tables[table]?[key];
  }

  @override
  Future<List<TekKidRecord>> listRecords(
    String table, {
    int? limit,
  }) async {
    _ensureOpen();
    final bucket = _tables[table];
    if (bucket == null || bucket.isEmpty) return const [];
    final records = bucket.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    if (limit != null && limit >= 0 && records.length > limit) {
      return records.sublist(0, limit);
    }
    return records;
  }

  @override
  Future<void> deleteRecord(String table, String key) async {
    _ensureOpen();
    _tables[table]?.remove(key);
  }

  @override
  Future<void> clearTable(String table) async {
    _ensureOpen();
    _tables.remove(table);
  }

  @override
  Future<void> close() async {
    _opened = false;
  }
}
