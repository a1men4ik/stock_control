enum UserRole {
  manager('manager', 'Руководитель'),
  storekeeper('storekeeper', 'Кладовщик'),
  buyer('buyer', 'Снабженец'),
  employee('employee', 'Сотрудник');

  final String code;
  final String label;
  const UserRole(this.code, this.label);

  static UserRole fromCode(String? code) {
    return UserRole.values.firstWhere(
      (r) => r.code == code,
      orElse: () => UserRole.employee,
    );
  }

  bool get canSeePrices => this == UserRole.manager || this == UserRole.buyer;
  bool get canOperateStock => this == UserRole.manager || this == UserRole.storekeeper;
  bool get canManageProcurement => this == UserRole.manager || this == UserRole.buyer;
  bool get isManager => this == UserRole.manager;
}

class UserProfile {
  final String id;
  final String fullName;
  final UserRole role;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.role,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        fullName: (json['full_name'] as String?) ?? 'Пользователь',
        role: UserRole.fromCode(json['role'] as String?),
      );
}

class Warehouse {
  final String id;
  final String name;
  final String address;

  const Warehouse({
    required this.id,
    required this.name,
    required this.address,
  });

  factory Warehouse.fromJson(Map<String, dynamic> json) => Warehouse(
        id: json['id'] as String,
        name: json['name'] as String,
        address: (json['address'] as String?) ?? '',
      );
}

class CategoryItem {
  final String id;
  final String name;

  const CategoryItem({required this.id, required this.name});

  factory CategoryItem.fromJson(Map<String, dynamic> json) => CategoryItem(
        id: json['id'] as String,
        name: json['name'] as String,
      );
}

class StockBalance {
  final String id;
  final String productId;
  final String warehouseId;
  final String? warehouseName;
  final double quantity;
  final double minQuantity;
  final String storageLocation;
  final int version;

  const StockBalance({
    required this.id,
    required this.productId,
    required this.warehouseId,
    this.warehouseName,
    required this.quantity,
    required this.minQuantity,
    required this.storageLocation,
    required this.version,
  });

  bool get isOutOfStock => quantity <= 0;
  bool get isDeficit => quantity > 0 && quantity < minQuantity;

  factory StockBalance.fromJson(Map<String, dynamic> json) => StockBalance(
        id: json['id'] as String,
        productId: json['product_id'] as String,
        warehouseId: json['warehouse_id'] as String,
        warehouseName: (json['warehouses'] is Map)
            ? json['warehouses']['name'] as String?
            : null,
        quantity: (json['quantity'] as num).toDouble(),
        minQuantity: (json['min_quantity'] as num).toDouble(),
        storageLocation: (json['storage_location'] as String?) ?? '-',
        version: (json['version'] as num?)?.toInt() ?? 1,
      );
}

class ProductItem {
  final String id;
  final String sku;
  final String barcode;
  final String name;
  final String unit;
  final String categoryId;
  final String categoryName;
  final String? imageUrl;
  final double? purchasePrice;
  final List<StockBalance> balances;

  const ProductItem({
    required this.id,
    required this.sku,
    required this.barcode,
    required this.name,
    required this.unit,
    required this.categoryId,
    required this.categoryName,
    this.imageUrl,
    this.purchasePrice,
    required this.balances,
  });

  double totalStock([String? warehouseId]) {
    if (warehouseId == null) {
      return balances.fold(0.0, (sum, b) => sum + b.quantity);
    }
    for (final b in balances) {
      if (b.warehouseId == warehouseId) return b.quantity;
    }
    return 0;
  }

  double minStock([String? warehouseId]) {
    if (warehouseId == null) {
      return balances.fold(0.0, (sum, b) => sum + b.minQuantity);
    }
    for (final b in balances) {
      if (b.warehouseId == warehouseId) return b.minQuantity;
    }
    return 0;
  }

  factory ProductItem.fromJson(Map<String, dynamic> json) {
    final costRaw = json['product_costs'];
    double? price;
    if (costRaw is Map && costRaw['purchase_price'] != null) {
      price = (costRaw['purchase_price'] as num).toDouble();
    } else if (costRaw is List && costRaw.isNotEmpty) {
      price = (costRaw.first['purchase_price'] as num?)?.toDouble();
    }
    final balList = (json['stock_balances'] as List?) ?? const [];
    return ProductItem(
      id: json['id'] as String,
      sku: json['sku'] as String,
      barcode: json['barcode'] as String,
      name: json['name'] as String,
      unit: json['unit'] as String,
      categoryId: json['category_id'] as String,
      categoryName: (json['categories'] is Map)
          ? (json['categories']['name'] as String? ?? '')
          : '',
      imageUrl: json['image_url'] as String?,
      purchasePrice: price,
      balances: balList
          .map((e) => StockBalance.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class StockMovement {
  final String id;
  final String operationId;
  final String type;
  final String productId;
  final String productName;
  final String productUnit;
  final String? warehouseFromId;
  final String? warehouseFromName;
  final String? warehouseToId;
  final String? warehouseToName;
  final double quantity;
  final String authorName;
  final String? recipient;
  final String? reason;
  final String? documentUrl;
  final DateTime createdAt;

  const StockMovement({
    required this.id,
    required this.operationId,
    required this.type,
    required this.productId,
    required this.productName,
    required this.productUnit,
    this.warehouseFromId,
    this.warehouseFromName,
    this.warehouseToId,
    this.warehouseToName,
    required this.quantity,
    required this.authorName,
    this.recipient,
    this.reason,
    this.documentUrl,
    required this.createdAt,
  });

  String get typeLabel {
    switch (type) {
      case 'receipt':
        return 'Поступление';
      case 'issue':
        return 'Выдача';
      case 'write_off':
        return 'Списание';
      case 'return':
        return 'Возврат';
      case 'transfer':
        return 'Перемещение';
      case 'adjustment':
        return 'Корректировка';
      default:
        return type;
    }
  }

  factory StockMovement.fromJson(Map<String, dynamic> json) => StockMovement(
        id: json['id'] as String,
        operationId: json['operation_id'] as String,
        type: json['type'] as String,
        productId: json['product_id'] as String,
        productName: (json['products'] is Map)
            ? (json['products']['name'] as String? ?? '')
            : '',
        productUnit: (json['products'] is Map)
            ? (json['products']['unit'] as String? ?? 'шт')
            : 'шт',
        warehouseFromId: json['warehouse_from_id'] as String?,
        warehouseFromName: (json['from_wh'] is Map)
            ? json['from_wh']['name'] as String?
            : null,
        warehouseToId: json['warehouse_to_id'] as String?,
        warehouseToName:
            (json['to_wh'] is Map) ? json['to_wh']['name'] as String? : null,
        quantity: (json['quantity'] as num).toDouble(),
        authorName: (json['profiles'] is Map)
            ? (json['profiles']['full_name'] as String? ?? 'Сотрудник')
            : 'Сотрудник',
        recipient: json['recipient'] as String?,
        reason: json['reason'] as String?,
        documentUrl: json['document_url'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class DashboardDayPoint {
  final String label;
  final double incoming;
  final double outgoing;

  const DashboardDayPoint({
    required this.label,
    required this.incoming,
    required this.outgoing,
  });
}

class DashboardSummary {
  final double totalValue;
  final int totalPositions;
  final int toPurchase;
  final int outOfStock;
  final List<DashboardDayPoint> series;

  const DashboardSummary({
    required this.totalValue,
    required this.totalPositions,
    required this.toPurchase,
    required this.outOfStock,
    required this.series,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final rawSeries = (json['series'] as List?) ?? const [];
    return DashboardSummary(
      totalValue: (json['total_value'] as num?)?.toDouble() ?? 0,
      totalPositions: (json['total_positions'] as num?)?.toInt() ?? 0,
      toPurchase: (json['to_purchase'] as num?)?.toInt() ?? 0,
      outOfStock: (json['out_of_stock'] as num?)?.toInt() ?? 0,
      series: rawSeries
          .map((e) => DashboardDayPoint(
                label: (e['label'] as String?) ?? '',
                incoming: (e['incoming'] as num?)?.toDouble() ?? 0,
                outgoing: (e['outgoing'] as num?)?.toDouble() ?? 0,
              ))
          .toList(),
    );
  }
}

class PurchaseRecommendation {
  final String productId;
  final String sku;
  final String productName;
  final String unit;
  final String warehouseId;
  final String warehouseName;
  final double currentStock;
  final double safetyStock;
  final double avgDailyConsumption;
  final double expectedIncoming;
  final double recommendedQty;
  final double purchasePrice;

  const PurchaseRecommendation({
    required this.productId,
    required this.sku,
    required this.productName,
    required this.unit,
    required this.warehouseId,
    required this.warehouseName,
    required this.currentStock,
    required this.safetyStock,
    required this.avgDailyConsumption,
    required this.expectedIncoming,
    required this.recommendedQty,
    required this.purchasePrice,
  });

  factory PurchaseRecommendation.fromJson(Map<String, dynamic> json) =>
      PurchaseRecommendation(
        productId: json['product_id'] as String,
        sku: json['sku'] as String,
        productName: json['product_name'] as String,
        unit: json['unit'] as String,
        warehouseId: json['warehouse_id'] as String,
        warehouseName: json['warehouse_name'] as String,
        currentStock: (json['current_stock'] as num).toDouble(),
        safetyStock: (json['safety_stock'] as num).toDouble(),
        avgDailyConsumption: (json['avg_daily_consumption'] as num).toDouble(),
        expectedIncoming: (json['expected_incoming'] as num).toDouble(),
        recommendedQty: (json['recommended_qty'] as num).toDouble(),
        purchasePrice: (json['purchase_price'] as num).toDouble(),
      );
}

class Supplier {
  final String id;
  final String name;
  final String contactPerson;
  final String phone;
  final String email;

  const Supplier({
    required this.id,
    required this.name,
    required this.contactPerson,
    required this.phone,
    required this.email,
  });

  factory Supplier.fromJson(Map<String, dynamic> json) => Supplier(
        id: json['id'] as String,
        name: json['name'] as String,
        contactPerson: json['contact_person'] as String,
        phone: json['phone'] as String,
        email: json['email'] as String,
      );
}

class PurchaseOrderLine {
  final String id;
  final String productId;
  final String productName;
  final String unit;
  final double orderedQty;
  final double receivedQty;
  final double unitPrice;

  const PurchaseOrderLine({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.orderedQty,
    required this.receivedQty,
    required this.unitPrice,
  });

  double get remainingQty => orderedQty - receivedQty;

  factory PurchaseOrderLine.fromJson(Map<String, dynamic> json) =>
      PurchaseOrderLine(
        id: json['id'] as String,
        productId: json['product_id'] as String,
        productName: (json['products'] is Map)
            ? (json['products']['name'] as String? ?? '')
            : '',
        unit: (json['products'] is Map)
            ? (json['products']['unit'] as String? ?? 'шт')
            : 'шт',
        orderedQty: (json['ordered_qty'] as num).toDouble(),
        receivedQty: (json['received_qty'] as num).toDouble(),
        unitPrice: (json['unit_price'] as num).toDouble(),
      );
}

class PurchaseOrder {
  final String id;
  final String orderNumber;
  final String supplierId;
  final String supplierName;
  final String warehouseId;
  final String warehouseName;
  final String status;
  final DateTime expectedDate;
  final DateTime createdAt;
  final List<PurchaseOrderLine> items;

  const PurchaseOrder({
    required this.id,
    required this.orderNumber,
    required this.supplierId,
    required this.supplierName,
    required this.warehouseId,
    required this.warehouseName,
    required this.status,
    required this.expectedDate,
    required this.createdAt,
    required this.items,
  });

  String get statusLabel {
    switch (status) {
      case 'draft':
        return 'Черновик';
      case 'ordered':
        return 'Заказано';
      case 'partially_received':
        return 'Частично получено';
      case 'received':
        return 'Получено';
      case 'cancelled':
        return 'Отменено';
      default:
        return status;
    }
  }

  factory PurchaseOrder.fromJson(Map<String, dynamic> json) => PurchaseOrder(
        id: json['id'] as String,
        orderNumber: json['order_number'] as String,
        supplierId: json['supplier_id'] as String,
        supplierName: (json['suppliers'] is Map)
            ? (json['suppliers']['name'] as String? ?? '')
            : '',
        warehouseId: json['warehouse_id'] as String,
        warehouseName: (json['warehouses'] is Map)
            ? (json['warehouses']['name'] as String? ?? '')
            : '',
        status: json['status'] as String,
        expectedDate: DateTime.parse(json['expected_date'] as String),
        createdAt: DateTime.parse(json['created_at'] as String),
        items: ((json['purchase_items'] as List?) ?? const [])
            .map((e) => PurchaseOrderLine.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class RequestItemLine {
  final String id;
  final String productId;
  final String productName;
  final String unit;
  final double quantity;

  const RequestItemLine({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.quantity,
  });

  factory RequestItemLine.fromJson(Map<String, dynamic> json) =>
      RequestItemLine(
        id: json['id'] as String,
        productId: json['product_id'] as String,
        productName: (json['products'] is Map)
            ? (json['products']['name'] as String? ?? '')
            : '',
        unit: (json['products'] is Map)
            ? (json['products']['unit'] as String? ?? 'шт')
            : 'шт',
        quantity: (json['quantity'] as num).toDouble(),
      );
}

class MaterialRequest {
  final String id;
  final String requestNumber;
  final String authorId;
  final String authorName;
  final String warehouseId;
  final String warehouseName;
  final String status;
  final String? comment;
  final DateTime createdAt;
  final DateTime? issuedAt;
  final List<RequestItemLine> items;

  const MaterialRequest({
    required this.id,
    required this.requestNumber,
    required this.authorId,
    required this.authorName,
    required this.warehouseId,
    required this.warehouseName,
    required this.status,
    this.comment,
    required this.createdAt,
    this.issuedAt,
    required this.items,
  });

  String get statusLabel {
    switch (status) {
      case 'new':
        return 'Новая';
      case 'approved':
        return 'Одобрена';
      case 'rejected':
        return 'Отклонена';
      case 'issued':
        return 'Выдана';
      default:
        return status;
    }
  }

  factory MaterialRequest.fromJson(Map<String, dynamic> json) =>
      MaterialRequest(
        id: json['id'] as String,
        requestNumber: json['request_number'] as String,
        authorId: json['author_id'] as String,
        authorName: (json['author'] is Map)
            ? (json['author']['full_name'] as String? ?? 'Сотрудник')
            : 'Сотрудник',
        warehouseId: json['warehouse_id'] as String,
        warehouseName: (json['warehouses'] is Map)
            ? (json['warehouses']['name'] as String? ?? '')
            : '',
        status: json['status'] as String,
        comment: json['comment'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        issuedAt: json['issued_at'] != null
            ? DateTime.parse(json['issued_at'] as String)
            : null,
        items: ((json['request_items'] as List?) ?? const [])
            .map((e) => RequestItemLine.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class InventoryLine {
  final String id;
  final String productId;
  final String productName;
  final String unit;
  final double expectedQty;
  final double actualQty;
  final int balanceVersion;

  const InventoryLine({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.expectedQty,
    required this.actualQty,
    required this.balanceVersion,
  });

  double get diff => actualQty - expectedQty;

  factory InventoryLine.fromJson(Map<String, dynamic> json) => InventoryLine(
        id: json['id'] as String,
        productId: json['product_id'] as String,
        productName: (json['products'] is Map)
            ? (json['products']['name'] as String? ?? '')
            : '',
        unit: (json['products'] is Map)
            ? (json['products']['unit'] as String? ?? 'шт')
            : 'шт',
        expectedQty: (json['expected_qty'] as num).toDouble(),
        actualQty: (json['actual_qty'] as num).toDouble(),
        balanceVersion: (json['balance_version'] as num).toInt(),
      );
}

class InventorySession {
  final String id;
  final String warehouseId;
  final String warehouseName;
  final String status;
  final String createdByName;
  final DateTime createdAt;
  final DateTime? approvedAt;
  final List<InventoryLine> items;

  const InventorySession({
    required this.id,
    required this.warehouseId,
    required this.warehouseName,
    required this.status,
    required this.createdByName,
    required this.createdAt,
    this.approvedAt,
    required this.items,
  });

  String get statusLabel {
    switch (status) {
      case 'draft':
        return 'Черновик';
      case 'pending_approval':
        return 'Ожидает подтверждения';
      case 'approved':
        return 'Подтверждена';
      case 'rejected':
        return 'Отклонена';
      default:
        return status;
    }
  }

  factory InventorySession.fromJson(Map<String, dynamic> json) =>
      InventorySession(
        id: json['id'] as String,
        warehouseId: json['warehouse_id'] as String,
        warehouseName: (json['warehouses'] is Map)
            ? (json['warehouses']['name'] as String? ?? '')
            : '',
        status: json['status'] as String,
        createdByName: (json['creator'] is Map)
            ? (json['creator']['full_name'] as String? ?? 'Кладовщик')
            : 'Кладовщик',
        createdAt: DateTime.parse(json['created_at'] as String),
        approvedAt: json['approved_at'] != null
            ? DateTime.parse(json['approved_at'] as String)
            : null,
        items: ((json['inventory_items'] as List?) ?? const [])
            .map((e) => InventoryLine.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
