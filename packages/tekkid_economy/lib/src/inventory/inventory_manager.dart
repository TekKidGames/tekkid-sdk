import 'dart:async';
import 'package:tekkid_core/tekkid_core.dart';
import '../models/economy_models.dart';

/// Unified inventory, currency balance, and audit ledger backed by
/// [TekKidDatabase] (SQLite on Mobile, In-Memory on Web/Test).
class InventoryManager {
  static const _inventoryTable = 'economy_inventory';
  static const _ledgerTable = 'economy_ledger';
  static const _ordersTable = 'economy_orders';

  final TekKidDatabase _db;
  final TekKidLogger? _logger;
  final DateTime Function() _now;
  final Map<String, int> _balances = <String, int>{};
  final StreamController<Map<String, int>> _balanceController =
      StreamController<Map<String, int>>.broadcast();

  int _seq = 0;

  InventoryManager({
    required TekKidDatabase database,
    TekKidLogger? logger,
    DateTime Function()? nowProvider,
  })  : _db = database,
        _logger = logger,
        _now = nowProvider ?? DateTime.now;

  Stream<Map<String, int>> get balanceStream => _balanceController.stream;

  Map<String, int> get balances => Map<String, int>.unmodifiable(_balances);

  int balanceOf(String sku) => _balances[sku] ?? 0;

  bool hasEntitlement(String sku) => balanceOf(sku) > 0;

  /// Loads persisted SKU balances from [TekKidDatabase].
  Future<void> load() async {
    await _db.open();
    final rows = await _db.listRecords(_inventoryTable);
    _balances.clear();
    for (final row in rows) {
      _balances[row.key] = (row.data['balance'] as num?)?.toInt() ?? 0;
    }
    _emitBalances();
  }

  /// Grants [amount] (> 0) of [sku] and writes an audit [LedgerEntry].
  Future<int> grant(
    String sku,
    int amount, {
    required String source,
  }) async {
    if (amount <= 0) return balanceOf(sku);
    final next = balanceOf(sku) + amount;
    await _persistDelta(sku, delta: amount, nextBalance: next, source: source);
    return next;
  }

  /// Spends [amount] (> 0) of [sku] if balance is sufficient.
  Future<bool> spend(
    String sku,
    int amount, {
    required String source,
  }) async {
    if (amount <= 0) return true;
    final current = balanceOf(sku);
    if (current < amount) return false;
    await _persistDelta(
      sku,
      delta: -amount,
      nextBalance: current - amount,
      source: source,
    );
    return true;
  }

  /// Grants an entire [RewardBundle] under a shared source tag.
  Future<void> grantBundle(RewardBundle bundle) async {
    for (final entry in bundle.grants.entries) {
      if (entry.value > 0) {
        await grant(entry.key, entry.value, source: bundle.source);
      }
    }
  }

  /// Records an IAP order in the persistent order log.
  Future<void> recordOrder(OrderRecord order) async {
    await _db.putRecord(
      _ordersTable,
      order.orderId,
      order.toJson(),
      updatedAtMs: order.timestampMs,
    );
    _logger?.info(
      'Economy',
      'Recorded order=${order.orderId} product=${order.productId} status=${order.status} restored=${order.restored}',
    );
  }

  Future<List<LedgerEntry>> recentLedger({int limit = 50}) async {
    final rows = await _db.listRecords(_ledgerTable, limit: limit);
    return rows.map((r) => LedgerEntry.fromJson(r.data)).toList(growable: false);
  }

  Future<List<OrderRecord>> recentOrders({int limit = 50}) async {
    final rows = await _db.listRecords(_ordersTable, limit: limit);
    return rows.map((r) => OrderRecord.fromJson(r.data)).toList(growable: false);
  }

  Future<void> _persistDelta(
    String sku, {
    required int delta,
    required int nextBalance,
    required String source,
  }) async {
    final ts = _now().millisecondsSinceEpoch;
    _balances[sku] = nextBalance;
    await _db.putRecord(
      _inventoryTable,
      sku,
      {'sku': sku, 'balance': nextBalance},
      updatedAtMs: ts,
    );

    _seq += 1;
    final entry = LedgerEntry(
      id: '${ts}_$_seq',
      sku: sku,
      delta: delta,
      balanceAfter: nextBalance,
      source: source,
      timestampMs: ts,
    );
    await _db.putRecord(
      _ledgerTable,
      entry.id,
      entry.toJson(),
      updatedAtMs: ts,
    );
    _emitBalances();
  }

  void _emitBalances() {
    if (!_balanceController.isClosed) {
      _balanceController.add(balances);
    }
  }

  Future<void> dispose() async {
    await _balanceController.close();
  }
}
