import 'package:flutter_test/flutter_test.dart';
import 'package:tekkid_core/tekkid_core.dart';
import 'package:tekkid_economy/tekkid_economy.dart';

void main() {
  group('InventoryManager', () {
    test(
      'grants, spends, bundles, persists across reload, and records orders',
      () async {
        final db = InMemoryTekKidDatabase();
        final inv = InventoryManager(database: db);
        await inv.load();

        await inv.grantBundle(
          const RewardBundle(
            source: 'beginner_pack',
            grants: {'coins': 500, 'jokers': 3, 'entitlement_no_ads': 1},
          ),
        );

        expect(inv.balanceOf('coins'), 500);
        expect(inv.balanceOf('jokers'), 3);
        expect(inv.hasEntitlement('entitlement_no_ads'), isTrue);

        expect(await inv.spend('coins', 200, source: 'theme_buy'), isTrue);
        expect(inv.balanceOf('coins'), 300);
        expect(await inv.spend('coins', 400, source: 'theme_buy'), isFalse);

        await inv.recordOrder(
          const OrderRecord(
            orderId: 'GPA.1234',
            productId: 'beginner_pack',
            status: 'purchased',
            restored: false,
            timestampMs: 1700000000000,
          ),
        );

        final ledger = await inv.recentLedger();
        expect(ledger.length, 4);
        final orders = await inv.recentOrders();
        expect(orders.single.orderId, 'GPA.1234');

        // Reload from database simulates cold restart.
        final reloaded = InventoryManager(database: db);
        await reloaded.load();
        expect(reloaded.balanceOf('coins'), 300);
        expect(reloaded.hasEntitlement('entitlement_no_ads'), isTrue);

        await inv.dispose();
        await reloaded.dispose();
      },
    );
  });
}
