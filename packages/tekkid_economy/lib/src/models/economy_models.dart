import 'package:meta/meta.dart';

/// Category of an inventory item or currency SKU.
enum EconomyItemKind {
  currency,
  consumable,
  entitlement,
}

/// Immutable grant/spend entry persisted in [TekKidDatabase].
@immutable
class LedgerEntry {
  final String id;
  final String sku;
  final int delta;
  final int balanceAfter;
  final String source;
  final int timestampMs;

  const LedgerEntry({
    required this.id,
    required this.sku,
    required this.delta,
    required this.balanceAfter,
    required this.source,
    required this.timestampMs,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'sku': sku,
        'delta': delta,
        'balance_after': balanceAfter,
        'source': source,
        'ts': timestampMs,
      };

  factory LedgerEntry.fromJson(Map<String, Object?> json) => LedgerEntry(
        id: json['id'] as String? ?? '',
        sku: json['sku'] as String? ?? '',
        delta: (json['delta'] as num?)?.toInt() ?? 0,
        balanceAfter: (json['balance_after'] as num?)?.toInt() ?? 0,
        source: json['source'] as String? ?? '',
        timestampMs: (json['ts'] as num?)?.toInt() ?? 0,
      );
}

/// Persisted IAP / store order record for audit and restore diagnostics.
@immutable
class OrderRecord {
  final String orderId;
  final String productId;
  final String status;
  final bool restored;
  final int timestampMs;

  const OrderRecord({
    required this.orderId,
    required this.productId,
    required this.status,
    required this.restored,
    required this.timestampMs,
  });

  Map<String, Object?> toJson() => {
        'order_id': orderId,
        'product_id': productId,
        'status': status,
        'restored': restored,
        'ts': timestampMs,
      };

  factory OrderRecord.fromJson(Map<String, Object?> json) => OrderRecord(
        orderId: json['order_id'] as String? ?? '',
        productId: json['product_id'] as String? ?? '',
        status: json['status'] as String? ?? '',
        restored: json['restored'] as bool? ?? false,
        timestampMs: (json['ts'] as num?)?.toInt() ?? 0,
      );
}

/// Atomic bundle of SKUs granted together (e.g. IAP pack or event milestone).
@immutable
class RewardBundle {
  final String source;
  final Map<String, int> grants;

  const RewardBundle({
    required this.source,
    required this.grants,
  });
}
