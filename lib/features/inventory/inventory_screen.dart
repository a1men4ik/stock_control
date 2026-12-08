import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';

class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final sessionsAsync = ref.watch(inventorySessionsProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: (profile != null && profile.role.canOperateStock)
          ? FloatingActionButton.extended(
              onPressed: () => _startInventoryDialog(context, ref),
              icon: const Icon(Icons.playlist_add_check),
              label: const Text('Новый пересчёт'),
            )
          : null,
      body: sessionsAsync.when(
        loading: () => const LoadingStateView(message: 'Загрузка инвентаризаций...'),
        error: (e, _) => ErrorStateView(
          error: e.toString(),
          onRetry: () => ref.invalidate(inventorySessionsProvider),
        ),
        data: (sessions) {
          if (sessions.isEmpty) {
            return const EmptyStateView(
              icon: Icons.fact_check_outlined,
              title: 'Сессий инвентаризации нет',
              subtitle: 'Создайте пересчёт фактических остатков по складу.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(inventorySessionsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: sessions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final s = sessions[i];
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
                            Expanded(
                              child: Text(
                                '${s.warehouseName} · ${AppFormatters.dateTime(s.createdAt)}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Chip(label: Text(s.statusLabel, style: const TextStyle(fontSize: 12))),
                          ],
                        ),
                        Text('Провёл: ${s.createdByName}',
                            style: const TextStyle(color: AppColors.secondary, fontSize: 12.5)),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowHeight: 36,
                            dataRowMinHeight: 34,
                            dataRowMaxHeight: 42,
                            columns: const [
                              DataColumn(label: Text('Товар')),
                              DataColumn(label: Text('По базе'), numeric: true),
                              DataColumn(label: Text('Факт'), numeric: true),
                              DataColumn(label: Text('Разница'), numeric: true),
                            ],
                            rows: s.items.map((it) {
                              final diff = it.diff;
                              final diffStr = diff > 0
                                  ? '+${AppFormatters.qty(diff)}'
                                  : AppFormatters.qty(diff);
                              return DataRow(cells: [
                                DataCell(Text(it.productName)),
                                DataCell(Text(AppFormatters.qty(it.expectedQty))),
                                DataCell(Text(AppFormatters.qty(it.actualQty))),
                                DataCell(Text(
                                  diffStr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: diff == 0
                                        ? AppColors.secondary
                                        : diff > 0
                                            ? AppColors.success
                                            : AppColors.danger,
                                  ),
                                )),
                              ]);
                            }).toList(),
                          ),
                        ),
                        if ((profile?.role.isManager ?? false) && s.status == 'pending_approval') ...[
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: () async {
                              final ok = await showConfirmDialog(
                                context,
                                title: 'Подтвердить инвентаризацию?',
                                message:
                                    'Будут созданы корректирующие движения по расхождениям на складе "${s.warehouseName}".',
                              );
                              if (!ok) return;
                              try {
                                await ref
                                    .read(supabaseServiceProvider)
                                    .confirmInventorySession(s.id, const Uuid().v4());
                                invalidateAllWarehouseData(ref);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Ошибка подтверждения: $e')),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.verified),
                            label: const Text('Подтвердить корректировки'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _startInventoryDialog(BuildContext context, WidgetRef ref) async {
    final warehouses = ref.read(warehousesProvider).valueOrNull ?? [];
    final products = ref.read(catalogProvider).valueOrNull ?? [];
    if (warehouses.isEmpty || products.isEmpty) return;

    String whId = warehouses.first.id;
    final Map<String, TextEditingController> ctrls = {};

    List<ProductItem> productsOnWh(String id) => products
        .where((p) => p.balances.any((b) => b.warehouseId == id))
        .take(8)
        .toList();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final whItems = productsOnWh(whId);
          for (final p in whItems) {
            ctrls.putIfAbsent(
              '${whId}_${p.id}',
              () => TextEditingController(text: AppFormatters.qty(p.totalStock(whId))),
            );
          }

          return AlertDialog(
            title: const Text('Пересчёт фактических остатков'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(whId),
                      initialValue: whId,
                      decoration: const InputDecoration(labelText: 'Склад'),
                      items: warehouses
                          .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSt(() => whId = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    ...whItems.map((p) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text('${p.name}\nПо базе: ${AppFormatters.qty(p.totalStock(whId), p.unit)}',
                                    style: const TextStyle(fontSize: 13)),
                              ),
                              SizedBox(
                                width: 90,
                                child: TextField(
                                  controller: ctrls['${whId}_${p.id}'],
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(labelText: 'Факт'),
                                ),
                              ),
                            ],
                          ),
                        )),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
              ElevatedButton(
                onPressed: () async {
                  final list = <({String productId, double actualQty})>[];
                  for (final p in whItems) {
                    final raw = ctrls['${whId}_${p.id}']?.text ?? '0';
                    final val = double.tryParse(raw.replaceAll(',', '.')) ?? 0;
                    list.add((productId: p.id, actualQty: val < 0 ? 0 : val));
                  }
                  await ref
                      .read(supabaseServiceProvider)
                      .createInventorySession(warehouseId: whId, items: list);
                  invalidateAllWarehouseData(ref);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Отправить руководителю'),
              ),
            ],
          );
        },
      ),
    );
  }
}
