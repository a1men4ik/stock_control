import 'dart:math' as math;

enum MovementKind { receipt, issue, writeOff, returnOp, transfer, adjustment }

enum RequestStatus { newReq, approved, rejected, issued }

enum PurchaseStatus { draft, ordered, partiallyReceived, received, cancelled }

class MovementInput {
  final MovementKind kind;
  final double quantity;
  final String? warehouseFromId;
  final String? warehouseToId;
  final String? recipient;
  final String? reason;
  final String? relatedMovementId;

  const MovementInput({
    required this.kind,
    required this.quantity,
    this.warehouseFromId,
    this.warehouseToId,
    this.recipient,
    this.reason,
    this.relatedMovementId,
  });
}

class InventoryLineDiff {
  final String productId;
  final double expectedQty;
  final double actualQty;

  const InventoryLineDiff({
    required this.productId,
    required this.expectedQty,
    required this.actualQty,
  });

  double get diff => actualQty - expectedQty;
  bool get hasDifference => diff.abs() > 1e-6;
}

class BusinessLogic {
  static const Set<String> pieceUnits = {'шт', 'уп', 'компл'};

  /// Средний дневной расход за 30 календарных дней по выдачам (issue) и списаниям (write_off).
  /// Перемещения (transfer) и корректировки не считаются расходом организации.
  static double calculateAverageDailyConsumption({
    required List<({String type, double quantity, DateTime createdAt})> movements,
    required DateTime now,
  }) {
    final cutoff = now.subtract(const Duration(days: 30));
    double totalOut = 0;
    for (final m in movements) {
      if ((m.type == 'issue' || m.type == 'write_off') && !m.createdAt.isBefore(cutoff)) {
        totalOut += m.quantity;
      }
    }
    return totalOut / 30.0;
  }

  /// Закуп = max(0, средний_расход * период + страховой_запас - остаток - ожидаемое_поступление)
  /// Для штучных товаров округляется вверх.
  static double calculatePurchaseRecommendation({
    required double avgDailyConsumption,
    required int periodDays,
    required double safetyStock,
    required double currentStock,
    required double expectedIncoming,
    required String unit,
  }) {
    final raw = avgDailyConsumption * periodDays +
        safetyStock -
        currentStock -
        expectedIncoming;
    if (raw <= 0) return 0;
    if (pieceUnits.contains(unit)) {
      return raw.ceilToDouble();
    }
    return double.parse(raw.toStringAsFixed(2));
  }

  /// Валидация параметров складской операции на клиенте до отправки в RPC.
  static String? validateMovementInput(MovementInput input) {
    if (input.quantity <= 0) {
      return 'Количество должно быть больше нуля';
    }
    switch (input.kind) {
      case MovementKind.receipt:
        if (input.warehouseToId == null || input.warehouseToId!.isEmpty) {
          return 'Выберите склад для приёмки';
        }
      case MovementKind.issue:
        if (input.warehouseFromId == null || input.warehouseFromId!.isEmpty) {
          return 'Выберите склад списания';
        }
        if (input.recipient == null || input.recipient!.trim().isEmpty) {
          return 'Укажите получателя при выдаче';
        }
      case MovementKind.writeOff:
        if (input.warehouseFromId == null || input.warehouseFromId!.isEmpty) {
          return 'Выберите склад списания';
        }
        if (input.reason == null || input.reason!.trim().isEmpty) {
          return 'Укажите причину списания';
        }
      case MovementKind.returnOp:
        if (input.warehouseToId == null || input.warehouseToId!.isEmpty) {
          return 'Выберите склад возврата';
        }
        if (input.relatedMovementId == null || input.relatedMovementId!.isEmpty) {
          return 'Выберите исходную выдачу для возврата';
        }
      case MovementKind.transfer:
        if (input.warehouseFromId == null || input.warehouseToId == null) {
          return 'Выберите склад-отправитель и склад-получатель';
        }
        if (input.warehouseFromId == input.warehouseToId) {
          return 'Склады перемещения должны различаться';
        }
      case MovementKind.adjustment:
        return 'Корректировка создаётся только подтверждением инвентаризации';
    }
    return null;
  }

  /// Расчёт разниц при инвентаризации.
  static List<InventoryLineDiff> calculateInventoryDiffs(
    List<({String productId, double expectedQty, double actualQty})> lines,
  ) {
    return lines
        .map((e) => InventoryLineDiff(
              productId: e.productId,
              expectedQty: math.max(0, e.expectedQty),
              actualQty: math.max(0, e.actualQty),
            ))
        .toList();
  }

  /// Проверка допустимых переходов статусов заявок (защита от повторной выдачи).
  static bool canTransitionRequestStatus(RequestStatus from, RequestStatus to) {
    switch (from) {
      case RequestStatus.newReq:
        return to == RequestStatus.approved || to == RequestStatus.rejected;
      case RequestStatus.approved:
        return to == RequestStatus.issued || to == RequestStatus.rejected;
      case RequestStatus.rejected:
      case RequestStatus.issued:
        return false;
    }
  }

  /// Проверка допустимых переходов статусов заказов поставщику.
  static bool canTransitionPurchaseStatus(PurchaseStatus from, PurchaseStatus to) {
    switch (from) {
      case PurchaseStatus.draft:
        return to == PurchaseStatus.ordered || to == PurchaseStatus.cancelled;
      case PurchaseStatus.ordered:
        return to == PurchaseStatus.partiallyReceived ||
            to == PurchaseStatus.received ||
            to == PurchaseStatus.cancelled;
      case PurchaseStatus.partiallyReceived:
        return to == PurchaseStatus.partiallyReceived ||
            to == PurchaseStatus.received ||
            to == PurchaseStatus.cancelled;
      case PurchaseStatus.received:
      case PurchaseStatus.cancelled:
        return false;
    }
  }
}
