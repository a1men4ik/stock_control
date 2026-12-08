import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/core/utils/business_logic.dart';

void main() {
  test('Расчёт недостач и излишков при инвентаризации', () {
    final diffs = BusinessLogic.calculateInventoryDiffs([
      (productId: 'p1', expectedQty: 120, actualQty: 115),
      (productId: 'p2', expectedQty: 45, actualQty: 45),
      (productId: 'p3', expectedQty: 30, actualQty: 32),
      (productId: 'p4', expectedQty: 18, actualQty: 17),
    ]);

    expect(diffs[0].diff, -5);
    expect(diffs[0].hasDifference, isTrue);

    expect(diffs[1].diff, 0);
    expect(diffs[1].hasDifference, isFalse);

    expect(diffs[2].diff, 2);
    expect(diffs[3].diff, -1);
  });
}
