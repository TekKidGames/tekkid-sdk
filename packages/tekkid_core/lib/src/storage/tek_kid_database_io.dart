import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'tek_kid_database.dart';

/// Creates a SQLite-backed database on Android/iOS, or falls back to
/// [InMemoryTekKidDatabase] on desktop/headless test VMs where sqflite
/// native bindings are not registered.
TekKidDatabase createPlatformTekKidDatabase({
  String dbName = 'tekkid_sdk.db',
}) {
  if (Platform.isAndroid || Platform.isIOS) {
    return SqfliteTekKidDatabase(dbName: dbName);
  }
  return InMemoryTekKidDatabase();
}

/// Mobile SQLite implementation of [TekKidDatabase] using `sqflite`.
class SqfliteTekKidDatabase implements TekKidDatabase {
  static const _recordsTable = 'tekkid_records';

  final String dbName;
  Database? _db;

  SqfliteTekKidDatabase({this.dbName = 'tekkid_sdk.db'});

  @override
  bool get isPersistent => true;

  @override
  Future<void> open() async {
    if (_db != null && _db!.isOpen) return;
    final dir = await getDatabasesPath();
    final dbPath = p.join(dir, dbName);
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_recordsTable (
            table_name TEXT NOT NULL,
            record_key TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (table_name, record_key)
          )
        ''');
        await db.execute('''
          CREATE INDEX idx_tekkid_records_table_updated
          ON $_recordsTable (table_name, updated_at DESC)
        ''');
      },
    );
  }

  Future<Database> _requireDb() async {
    if (_db == null || !_db!.isOpen) {
      await open();
    }
    return _db!;
  }

  @override
  Future<void> putRecord(
    String table,
    String key,
    Map<String, Object?> data, {
    int? updatedAtMs,
  }) async {
    final db = await _requireDb();
    await db.insert(
      _recordsTable,
      {
        'table_name': table,
        'record_key': key,
        'payload_json': jsonEncode(data),
        'updated_at': updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<TekKidRecord?> getRecord(String table, String key) async {
    final db = await _requireDb();
    final rows = await db.query(
      _recordsTable,
      where: 'table_name = ? AND record_key = ?',
      whereArgs: [table, key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _fromRow(rows.first);
  }

  @override
  Future<List<TekKidRecord>> listRecords(
    String table, {
    int? limit,
  }) async {
    final db = await _requireDb();
    final rows = await db.query(
      _recordsTable,
      where: 'table_name = ?',
      whereArgs: [table],
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  @override
  Future<void> deleteRecord(String table, String key) async {
    final db = await _requireDb();
    await db.delete(
      _recordsTable,
      where: 'table_name = ? AND record_key = ?',
      whereArgs: [table, key],
    );
  }

  @override
  Future<void> clearTable(String table) async {
    final db = await _requireDb();
    await db.delete(
      _recordsTable,
      where: 'table_name = ?',
      whereArgs: [table],
    );
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  TekKidRecord _fromRow(Map<String, Object?> row) {
    final decoded = jsonDecode(row['payload_json'] as String);
    final data = decoded is Map<String, dynamic>
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{};
    return TekKidRecord(
      table: row['table_name'] as String,
      key: row['record_key'] as String,
      data: data,
      updatedAtMs: (row['updated_at'] as num).toInt(),
    );
  }
}
