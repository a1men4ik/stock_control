import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';

class ProcurementScreen extends ConsumerWidget {
  const ProcurementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: const [
          TabBar(
            labelColor: AppColors.primary,
            tabs: [
              Tab(text: 'Рекомендации'),
              Tab(text: 'Заказы поставщикам'),
              Tab(text: 'Поставщики'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _RecommendationsTab(),
                _OrdersTab(),
                _SuppliersTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendationsTab extends ConsumerWidget {
  const _RecommendationsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recAsync = ref.watch(recommendationsProvider);

    return recAsync.when(
      loading: () => const LoadingStateView(message: 'Расчёт рекомендаций за 30 дней...'),
      error: (e, _) => ErrorStateView(
        error: e.toString(),
        onRetry: () => ref.invalidate(recommendationsProvider),
      ),
      data: (items) {
        final needed = items.where((r) => r.recommendedQty > 0).toList();
        if (needed.isEmpty) {
          return const EmptyStateView(
            icon: Icons.check_circle_outline,
            title: 'Закупка не требуется',
            subtitle: 'Все позиции обеспечены с учётом расхода и ожидаемых поставок.',
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(recommendationsProvider),
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: needed.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final r = needed[i];
              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: ListTile(
                  title: Text('${r.sku} · ${r.productName}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${r.warehouseName}\n'
                    'Остаток: ${AppFormatters.qty(r.currentStock, r.unit)} · '
                    'Ср. расход/день: ${r.avgDailyConsumption} · '
                    'Страх. запас: ${AppFormatters.qty(r.safetyStock)} · '
                    'В пути: ${AppFormatters.qty(r.expectedIncoming)}',
                  ),
                  isThreeLine: true,
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Закупить ${AppFormatters.qty(r.recommendedQty, r.unit)}',
                        style: const TextStyle(
                            color: AppColors.warning, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        AppFormatters.money(r.recommendedQty * r.purchasePrice),
                        style: const TextStyle(fontSize: 12, color: AppColors.secondary),
                      ),
                    ],
                  ),
                  onTap: () => _quickCreateOrderFromRec(context, ref, r),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _quickCreateOrderFromRec(
    BuildContext context,
    WidgetRef ref,
    PurchaseRecommendation rec,
  ) async {
    final suppliers = ref.read(suppliersProvider).valueOrNull ?? [];
    if (suppliers.isEmpty) return;

    String supplierId = suppliers.first.id;
    String status = 'ordered';
    final qtyCtrl = TextEditingController(text: rec.recommendedQty.toString());

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text('Заказать: ${rec.productName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey(supplierId),
                initialValue: supplierId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Поставщик'),
                items: suppliers
                    .map((s) => DropdownMenuItem(value: s.id, child: Text(s.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setSt(() => supplierId = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Количество (${rec.unit})'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(status),
                initialValue: status,
                decoration: const InputDecoration(labelText: 'Начальный статус'),
                items: const [
                  DropdownMenuItem(value: 'draft', child: Text('Черновик')),
                  DropdownMenuItem(value: 'ordered', child: Text('Заказано')),
                ],
                onChanged: (v) {
                  if (v != null) setSt(() => status = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            ElevatedButton(
              onPressed: () async {
                final q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
                if (q <= 0) return;
                await ref.read(supabaseServiceProvider).createPurchaseOrder(
                  supplierId: supplierId,
                  warehouseId: rec.warehouseId,
                  expectedDate: DateTime.now().add(const Duration(days: 5)),
                  status: status,
                  items: [
                    (
                      productId: rec.productId,
                      orderedQty: q,
                      unitPrice: rec.purchasePrice,
                    ),
                  ],
                );
                invalidateAllWarehouseData(ref);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Заказ поставщику создан')),
                  );
                }
              },
              child: const Text('Создать заказ'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrdersTab extends ConsumerWidget {
  const _OrdersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(purchaseOrdersProvider);

    return ordersAsync.when(
      loading: () => const LoadingStateView(message: 'Загрузка заказов...'),
      error: (e, _) => ErrorStateView(
        error: e.toString(),
        onRetry: () => ref.invalidate(purchaseOrdersProvider),
      ),
      data: (orders) {
        if (orders.isEmpty) {
          return const EmptyStateView(
            icon: Icons.shopping_cart_outlined,
            title: 'Заказов нет',
            subtitle: 'Создайте заказ из вкладки «Рекомендации».',
          );
        }

        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(purchaseOrdersProvider),
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: orders.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final o = orders[i];
              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(o.orderNumber,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          Chip(label: Text(o.statusLabel, style: const TextStyle(fontSize: 12))),
                        ],
                      ),
                      Text(
                        '${o.supplierName} · ${o.warehouseName} · Ожидается: ${AppFormatters.date(o.expectedDate)}',
                        style: const TextStyle(color: AppColors.secondary, fontSize: 12.5),
                      ),
                      const Divider(height: 16),
                      ...o.items.map((it) => Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(child: Text(it.productName)),
                              Text(
                                '${AppFormatters.qty(it.receivedQty)} / ${AppFormatters.qty(it.orderedQty, it.unit)}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ],
                          )),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (o.status == 'draft')
                            ElevatedButton(
                              onPressed: () async {
                                await ref
                                    .read(supabaseServiceProvider)
                                    .updatePurchaseOrderStatus(o.id, 'ordered');
                                invalidateAllWarehouseData(ref);
                              },
                              child: const Text('Отправить поставщику'),
                            ),
                          if (o.status == 'ordered' || o.status == 'partially_received')
                            ElevatedButton.icon(
                              onPressed: () async {
                                final remaining = o.items
                                    .where((it) => it.remainingQty > 0)
                                    .map((it) => (
                                          productId: it.productId,
                                          receiveQty: it.remainingQty,
                                        ))
                                    .toList();
                                if (remaining.isEmpty) return;
                                final ok = await showConfirmDialog(
                                  context,
                                  title: 'Приёмка заказа ${o.orderNumber}',
                                  message: 'Оприходовать весь неполученный остаток на "${o.warehouseName}"?',
                                );
                                if (!ok) return;
                                await ref.read(supabaseServiceProvider).receivePurchaseOrder(
                                      orderId: o.id,
                                      items: remaining,
                                      operationId: const Uuid().v4(),
                                    );
                                invalidateAllWarehouseData(ref);
                              },
                              icon: const Icon(Icons.inventory),
                              label: const Text('Принять остаток'),
                            ),
                          if (o.status == 'draft' || o.status == 'ordered')
                            OutlinedButton(
                              onPressed: () async {
                                await ref
                                    .read(supabaseServiceProvider)
                                    .updatePurchaseOrderStatus(o.id, 'cancelled');
                                invalidateAllWarehouseData(ref);
                              },
                              child: const Text('Отменить'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _SuppliersTab extends ConsumerWidget {
  const _SuppliersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supAsync = ref.watch(suppliersProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addSupplier(context, ref),
        child: const Icon(Icons.add),
      ),
      body: supAsync.when(
        loading: () => const LoadingStateView(message: 'Загрузка поставщиков...'),
        error: (e, _) => ErrorStateView(
          error: e.toString(),
          onRetry: () => ref.invalidate(suppliersProvider),
        ),
        data: (sups) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
          itemCount: sups.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final s = sups[i];
            return Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AppColors.border),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.background,
                  child: Icon(Icons.local_shipping_outlined, color: AppColors.primary),
                ),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${s.contactPerson} · ${s.phone} · ${s.email}'),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _addSupplier(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новый поставщик'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Компания')),
              const SizedBox(height: 8),
              TextField(controller: contactCtrl, decoration: const InputDecoration(labelText: 'Контактное лицо')),
              const SizedBox(height: 8),
              TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Телефон')),
              const SizedBox(height: 8),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await ref.read(supabaseServiceProvider).createSupplier(
                    name: nameCtrl.text.trim(),
                    contactPerson: contactCtrl.text.trim(),
                    phone: phoneCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                  );
              ref.invalidate(suppliersProvider);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Добавить'),
          ),
        ],
      ),
    );
  }
}
