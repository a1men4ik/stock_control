import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';

class SupabaseService {
  final SupabaseClient client;

  SupabaseService(this.client);

  User? get currentUser => client.auth.currentUser;

  Future<UserProfile?> fetchCurrentProfile() async {
    final user = currentUser;
    if (user == null) return null;
    final data = await client
        .from('profiles')
        .select('id, full_name, role')
        .eq('id', user.id)
        .maybeSingle();
    if (data == null) return null;
    return UserProfile.fromJson(data);
  }

  Future<void> signIn(String email, String password) async {
    await client.auth.signInWithPassword(email: email.trim(), password: password);
  }

  Future<void> signOut() async {
    await client.auth.signOut();
  }

  Future<List<Warehouse>> fetchWarehouses() async {
    final rows = await client.from('warehouses').select().order('name');
    return (rows as List)
        .map((e) => Warehouse.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<CategoryItem>> fetchCategories() async {
    final rows = await client.from('categories').select().order('name');
    return (rows as List)
        .map((e) => CategoryItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ProductItem>> fetchCatalog({required bool includeCosts}) async {
    final selectClause = includeCosts
        ? '*, categories(name), product_costs(purchase_price), stock_balances(*, warehouses(name))'
        : '*, categories(name), stock_balances(*, warehouses(name))';
    final rows = await client.from('products').select(selectClause).order('name');
    return (rows as List)
        .map((e) => ProductItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ProductItem?> findProductByBarcodeOrSku(
    String code, {
    required bool includeCosts,
  }) async {
    final clean = code.trim();
    if (clean.isEmpty) return null;
    final selectClause = includeCosts
        ? '*, categories(name), product_costs(purchase_price), stock_balances(*, warehouses(name))'
        : '*, categories(name), stock_balances(*, warehouses(name))';
    final rows = await client
        .from('products')
        .select(selectClause)
        .or('barcode.eq.$clean,sku.eq.$clean')
        .limit(1);
    final list = rows as List;
    if (list.isEmpty) return null;
    return ProductItem.fromJson(list.first as Map<String, dynamic>);
  }

  Future<void> updateProductPrice(String productId, double newPrice) async {
    await client.from('product_costs').upsert({
      'product_id': productId,
      'purchase_price': newPrice,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<DashboardSummary> fetchDashboardSummary({
    String? warehouseId,
    int days = 7,
  }) async {
    final res = await client.rpc('get_dashboard_summary', params: {
      'p_warehouse_id': warehouseId,
      'p_days': days,
    });
    return DashboardSummary.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<List<StockMovement>> fetchMovements({
    String? warehouseId,
    int limit = 80,
  }) async {
    var query = client.from('stock_movements').select(
          '*, products(name, unit), '
          'from_wh:warehouses!stock_movements_warehouse_from_id_fkey(name), '
          'to_wh:warehouses!stock_movements_warehouse_to_id_fkey(name), '
          'profiles(full_name)',
        );
    if (warehouseId != null) {
      query = query.or(
        'warehouse_from_id.eq.$warehouseId,warehouse_to_id.eq.$warehouseId',
      );
    }
    final rows = await query.order('created_at', ascending: false).limit(limit);
    return (rows as List)
        .map((e) => StockMovement.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<StockMovement>> fetchRecentIssuesForProduct(String productId) async {
    final rows = await client
        .from('stock_movements')
        .select(
          '*, products(name, unit), '
          'from_wh:warehouses!stock_movements_warehouse_from_id_fkey(name), '
          'to_wh:warehouses!stock_movements_warehouse_to_id_fkey(name), '
          'profiles(full_name)',
        )
        .eq('product_id', productId)
        .eq('type', 'issue')
        .order('created_at', ascending: false)
        .limit(20);
    return (rows as List)
        .map((e) => StockMovement.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> uploadInvoiceImage(Uint8List bytes, String fileName) async {
    final path = '${DateTime.now().millisecondsSinceEpoch}_$fileName';
    await client.storage.from('invoices').uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
    return path;
  }

  Future<Map<String, dynamic>> performStockMovement({
    required String operationId,
    required String type,
    required String productId,
    String? warehouseFromId,
    String? warehouseToId,
    required double quantity,
    String? recipient,
    String? reason,
    String? relatedMovementId,
    String? documentUrl,
  }) async {
    final res = await client.rpc('perform_stock_movement', params: {
      'p_operation_id': operationId,
      'p_type': type,
      'p_product_id': productId,
      'p_warehouse_from_id': warehouseFromId,
      'p_warehouse_to_id': warehouseToId,
      'p_quantity': quantity,
      'p_recipient': recipient,
      'p_reason': reason,
      'p_related_movement_id': relatedMovementId,
      'p_document_url': documentUrl,
    });
    return Map<String, dynamic>.from(res as Map);
  }

  Future<bool> checkOperationApplied(String operationId) async {
    final row = await client
        .from('stock_movements')
        .select('id')
        .eq('operation_id', operationId)
        .maybeSingle();
    return row != null;
  }

  // Requests
  Future<List<MaterialRequest>> fetchRequests() async {
    final rows = await client
        .from('requests')
        .select(
          '*, author:profiles!requests_author_id_fkey(full_name), '
          'warehouses(name), request_items(*, products(name, unit))',
        )
        .order('created_at', ascending: false)
        .limit(60);
    return (rows as List)
        .map((e) => MaterialRequest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createRequest({
    required String warehouseId,
    required String comment,
    required List<({String productId, double quantity})> items,
  }) async {
    final user = currentUser!;
    final num = 'REQ-${DateTime.now().millisecondsSinceEpoch}';
    final inserted = await client
        .from('requests')
        .insert({
          'request_number': num,
          'author_id': user.id,
          'warehouse_id': warehouseId,
          'status': 'new',
          'comment': comment,
        })
        .select('id')
        .single();
    final reqId = inserted['id'] as String;
    await client.from('request_items').insert(
          items
              .map((i) => {
                    'request_id': reqId,
                    'product_id': i.productId,
                    'quantity': i.quantity,
                  })
              .toList(),
        );
  }

  Future<void> updateRequestStatus(String requestId, String status) async {
    await client.from('requests').update({
      'status': status,
      if (status == 'approved') 'approved_by': currentUser!.id,
    }).eq('id', requestId);
  }

  Future<void> issueEmployeeRequest(String requestId, String operationId) async {
    await client.rpc('issue_employee_request', params: {
      'p_request_id': requestId,
      'p_operation_id': operationId,
    });
  }

  // Procurement
  Future<List<PurchaseRecommendation>> fetchRecommendations({
    String? warehouseId,
    int periodDays = 7,
  }) async {
    final res = await client.rpc('get_purchase_recommendations', params: {
      'p_warehouse_id': warehouseId,
      'p_period_days': periodDays,
    });
    return (res as List)
        .map((e) => PurchaseRecommendation.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<Supplier>> fetchSuppliers() async {
    final rows = await client.from('suppliers').select().order('name');
    return (rows as List)
        .map((e) => Supplier.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createSupplier({
    required String name,
    required String contactPerson,
    required String phone,
    required String email,
  }) async {
    await client.from('suppliers').insert({
      'name': name,
      'contact_person': contactPerson,
      'phone': phone,
      'email': email,
    });
  }

  Future<List<PurchaseOrder>> fetchPurchaseOrders() async {
    final rows = await client
        .from('purchase_orders')
        .select(
          '*, suppliers(name), warehouses(name), '
          'purchase_items(*, products(name, unit))',
        )
        .order('created_at', ascending: false)
        .limit(60);
    return (rows as List)
        .map((e) => PurchaseOrder.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createPurchaseOrder({
    required String supplierId,
    required String warehouseId,
    required DateTime expectedDate,
    required String status,
    required List<({String productId, double orderedQty, double unitPrice})> items,
  }) async {
    final num = 'PO-${DateTime.now().millisecondsSinceEpoch}';
    final po = await client
        .from('purchase_orders')
        .insert({
          'order_number': num,
          'supplier_id': supplierId,
          'warehouse_id': warehouseId,
          'status': status,
          'expected_date': expectedDate.toIso8601String().split('T').first,
          'created_by': currentUser!.id,
        })
        .select('id')
        .single();
    final poId = po['id'] as String;
    await client.from('purchase_items').insert(
          items
              .map((i) => {
                    'purchase_order_id': poId,
                    'product_id': i.productId,
                    'ordered_qty': i.orderedQty,
                    'unit_price': i.unitPrice,
                  })
              .toList(),
        );
  }

  Future<void> updatePurchaseOrderStatus(String orderId, String status) async {
    await client
        .from('purchase_orders')
        .update({'status': status})
        .eq('id', orderId);
  }

  Future<void> receivePurchaseOrder({
    required String orderId,
    required List<({String productId, double receiveQty})> items,
    required String operationId,
  }) async {
    await client.rpc('receive_purchase_order', params: {
      'p_order_id': orderId,
      'p_items': items
          .map((e) => {'product_id': e.productId, 'receive_qty': e.receiveQty})
          .toList(),
      'p_operation_id': operationId,
    });
  }

  // Inventory
  Future<List<InventorySession>> fetchInventorySessions() async {
    final rows = await client
        .from('inventory_sessions')
        .select(
          '*, warehouses(name), creator:profiles!inventory_sessions_created_by_fkey(full_name), '
          'inventory_items(*, products(name, unit))',
        )
        .order('created_at', ascending: false);
    return (rows as List)
        .map((e) => InventorySession.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createInventorySession({
    required String warehouseId,
    required List<({String productId, double actualQty})> items,
  }) async {
    await client.rpc('create_inventory_session', params: {
      'p_warehouse_id': warehouseId,
      'p_items': items
          .map((e) => {'product_id': e.productId, 'actual_qty': e.actualQty})
          .toList(),
    });
  }

  Future<void> confirmInventorySession(String sessionId, String operationId) async {
    await client.rpc('confirm_inventory_session', params: {
      'p_session_id': sessionId,
      'p_operation_id': operationId,
    });
  }

  // Employees & warehouse access (Manager)
  Future<List<Map<String, dynamic>>> fetchEmployeesWithAccess() async {
    final profiles = await client
        .from('profiles')
        .select('id, full_name, role, warehouse_access(warehouse_id)')
        .order('role');
    return List<Map<String, dynamic>>.from(profiles as List);
  }

  Future<void> toggleWarehouseAccess({
    required String userId,
    required String warehouseId,
    required bool grant,
  }) async {
    if (grant) {
      await client.from('warehouse_access').upsert({
        'user_id': userId,
        'warehouse_id': warehouseId,
      }, onConflict: 'user_id,warehouse_id');
    } else {
      await client
          .from('warehouse_access')
          .delete()
          .eq('user_id', userId)
          .eq('warehouse_id', warehouseId);
    }
  }
}
