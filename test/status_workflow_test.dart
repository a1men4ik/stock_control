import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/core/utils/business_logic.dart';

void main() {
  test('Запрет повторной выдачи заявки и переходы статусов закупок', () {
    expect(
      BusinessLogic.canTransitionRequestStatus(
        RequestStatus.approved,
        RequestStatus.issued,
      ),
      isTrue,
    );
    expect(
      BusinessLogic.canTransitionRequestStatus(
        RequestStatus.issued,
        RequestStatus.issued,
      ),
      isFalse,
    );
    expect(
      BusinessLogic.canTransitionRequestStatus(
        RequestStatus.newReq,
        RequestStatus.issued,
      ),
      isFalse,
    );
    expect(
      BusinessLogic.canTransitionPurchaseStatus(
        PurchaseStatus.ordered,
        PurchaseStatus.partiallyReceived,
      ),
      isTrue,
    );
    expect(
      BusinessLogic.canTransitionPurchaseStatus(
        PurchaseStatus.received,
        PurchaseStatus.cancelled,
      ),
      isFalse,
    );
  });
}
