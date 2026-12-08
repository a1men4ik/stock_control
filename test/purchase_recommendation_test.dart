import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/core/utils/business_logic.dart';

void main() {
  group('Алгоритм рекомендации по закупке', () {
    test('Точный пример из задания: 12*7 + 10 - 35 - 20 = 39 шт', () {
      final qty = BusinessLogic.calculatePurchaseRecommendation(
        avgDailyConsumption: 12,
        periodDays: 7,
        safetyStock: 10,
        currentStock: 35,
        expectedIncoming: 20,
        unit: 'шт',
      );
      expect(qty, 39);
    });

    test('Средний расход за 30 дней игнорирует перемещения (transfer)', () {
      final now = DateTime(2026, 12, 9);
      final avg = BusinessLogic.calculateAverageDailyConsumption(
        now: now,
        movements: [
          (type: 'issue', quantity: 240, createdAt: now.subtract(const Duration(days: 5))),
          (type: 'write_off', quantity: 60, createdAt: now.subtract(const Duration(days: 10))),
          (type: 'transfer', quantity: 500, createdAt: now.subtract(const Duration(days: 2))),
          (type: 'issue', quantity: 900, createdAt: now.subtract(const Duration(days: 40))),
        ],
      );
      expect(avg, 10.0); // (240 + 60) / 30
    });

    test('Округляет вверх для штучных товаров и возвращает 0 при профиците', () {
      final roundedUp = BusinessLogic.calculatePurchaseRecommendation(
        avgDailyConsumption: 1.2,
        periodDays: 7,
        safetyStock: 5,
        currentStock: 10,
        expectedIncoming: 0,
        unit: 'шт',
      );
      expect(roundedUp, 4); // 8.4 + 5 - 10 = 3.4 -> ceil = 4

      final surplus = BusinessLogic.calculatePurchaseRecommendation(
        avgDailyConsumption: 1,
        periodDays: 7,
        safetyStock: 5,
        currentStock: 30,
        expectedIncoming: 10,
        unit: 'шт',
      );
      expect(surplus, 0);
    });
  });
}
