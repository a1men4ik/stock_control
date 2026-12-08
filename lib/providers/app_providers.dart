import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import '../services/supabase_service.dart';

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  return Supabase.instance.client;
});

final supabaseServiceProvider = Provider<SupabaseService>((ref) {
  return SupabaseService(ref.watch(supabaseClientProvider));
});

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseClientProvider).auth.onAuthStateChange;
});

final currentProfileProvider = FutureProvider<UserProfile?>((ref) async {
  ref.watch(authStateProvider);
  return ref.read(supabaseServiceProvider).fetchCurrentProfile();
});

final isOnlineProvider = StreamProvider<bool>((ref) async* {
  final conn = Connectivity();
  final initial = await conn.checkConnectivity();
  yield !initial.every((r) => r == ConnectivityResult.none);
  await for (final results in conn.onConnectivityChanged) {
    yield !results.every((r) => r == ConnectivityResult.none);
  }
});

final selectedWarehouseFilterProvider = StateProvider<String?>((ref) => null);
final selectedPeriodDaysProvider = StateProvider<int>((ref) => 7);

final warehousesProvider = FutureProvider<List<Warehouse>>((ref) async {
  ref.watch(authStateProvider);
  return ref.read(supabaseServiceProvider).fetchWarehouses();
});

final categoriesProvider = FutureProvider<List<CategoryItem>>((ref) async {
  ref.watch(authStateProvider);
  return ref.read(supabaseServiceProvider).fetchCategories();
});

final catalogProvider = FutureProvider<List<ProductItem>>((ref) async {
  final profile = await ref.watch(currentProfileProvider.future);
  if (profile == null) return [];
  return ref
      .read(supabaseServiceProvider)
      .fetchCatalog(includeCosts: profile.role.canSeePrices);
});

final dashboardSummaryProvider = FutureProvider<DashboardSummary>((ref) async {
  final whId = ref.watch(selectedWarehouseFilterProvider);
  final days = ref.watch(selectedPeriodDaysProvider);
  return ref
      .read(supabaseServiceProvider)
      .fetchDashboardSummary(warehouseId: whId, days: days);
});

final movementsProvider = FutureProvider<List<StockMovement>>((ref) async {
  final whId = ref.watch(selectedWarehouseFilterProvider);
  return ref.read(supabaseServiceProvider).fetchMovements(warehouseId: whId);
});

final requestsProvider = FutureProvider<List<MaterialRequest>>((ref) async {
  return ref.read(supabaseServiceProvider).fetchRequests();
});

final recommendationsProvider =
    FutureProvider<List<PurchaseRecommendation>>((ref) async {
  final whId = ref.watch(selectedWarehouseFilterProvider);
  return ref
      .read(supabaseServiceProvider)
      .fetchRecommendations(warehouseId: whId, periodDays: 7);
});

final suppliersProvider = FutureProvider<List<Supplier>>((ref) async {
  return ref.read(supabaseServiceProvider).fetchSuppliers();
});

final purchaseOrdersProvider = FutureProvider<List<PurchaseOrder>>((ref) async {
  return ref.read(supabaseServiceProvider).fetchPurchaseOrders();
});

final inventorySessionsProvider =
    FutureProvider<List<InventorySession>>((ref) async {
  return ref.read(supabaseServiceProvider).fetchInventorySessions();
});

final employeesAccessProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return ref.read(supabaseServiceProvider).fetchEmployeesWithAccess();
});

void invalidateAllWarehouseData(WidgetRef ref) {
  ref.invalidate(catalogProvider);
  ref.invalidate(dashboardSummaryProvider);
  ref.invalidate(movementsProvider);
  ref.invalidate(requestsProvider);
  ref.invalidate(recommendationsProvider);
  ref.invalidate(purchaseOrdersProvider);
  ref.invalidate(inventorySessionsProvider);
}
