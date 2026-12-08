import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/core/utils/business_logic.dart';

void main() {
  group('Валидация складских операций', () {
    test('Запрет нулевого и отрицательного количества', () {
      final err = BusinessLogic.validateMovementInput(
        const MovementInput(
          kind: MovementKind.receipt,
          quantity: 0,
          warehouseToId: 'w1',
        ),
      );
      expect(err, isNotNull);
    });

    test('Списание требует обязательную причину', () {
      final err = BusinessLogic.validateMovementInput(
        const MovementInput(
          kind: MovementKind.writeOff,
          quantity: 5,
          warehouseFromId: 'w1',
          reason: '   ',
        ),
      );
      expect(err, isNotNull);
    });

    test('Выдача требует получателя, перемещение — разные склады', () {
      expect(
        BusinessLogic.validateMovementInput(
          const MovementInput(
            kind: MovementKind.issue,
            quantity: 3,
            warehouseFromId: 'w1',
          ),
        ),
        isNotNull,
      );

      expect(
        BusinessLogic.validateMovementInput(
          const MovementInput(
            kind: MovementKind.transfer,
            quantity: 3,
            warehouseFromId: 'w1',
            warehouseToId: 'w1',
          ),
        ),
        isNotNull,
      );

      expect(
        BusinessLogic.validateMovementInput(
          const MovementInput(
            kind: MovementKind.transfer,
            quantity: 3,
            warehouseFromId: 'w1',
            warehouseToId: 'w2',
          ),
        ),
        isNull,
      );
    });
  });
}
