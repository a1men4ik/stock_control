import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../providers/app_providers.dart';

class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final reqsAsync = ref.watch(requestsProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateRequestDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Новая заявка'),
      ),
      body: reqsAsync.when(
        loading: () => const LoadingStateView(message: 'Загрузка заявок...'),
        error: (e, _) => ErrorStateView(
          error: e.toString(),
          onRetry: () => ref.invalidate(requestsProvider),
        ),
        data: (reqs) {
          if (reqs.isEmpty) {
            return const EmptyStateView(
              icon: Icons.assignment_outlined,
              title: 'Заявок пока нет',
              subtitle: 'Нажмите «Новая заявка», чтобы запросить материалы со склада.',
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(requestsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: reqs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final r = reqs[i];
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
                            Text(r.requestNumber,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                            Chip(
                              label: Text(r.statusLabel, style: const TextStyle(fontSize: 12)),
                              backgroundColor: _statusColor(r.status).withAlpha(30),
                            ),
                          ],
                        ),
                        Text('${r.warehouseName} · ${r.authorName} · ${AppFormatters.dateTime(r.createdAt)}',
                            style: const TextStyle(color: AppColors.secondary, fontSize: 12.5)),
                        if (r.comment != null && r.comment!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('Комментарий: ${r.comment}'),
                        ],
                        const Divider(height: 18),
                        ...r.items.map((it) => Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: Text(it.productName)),
                                Text(AppFormatters.qty(it.quantity, it.unit),
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                              ],
                            )),
                        if (profile != null && profile.role.canOperateStock) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (r.status == 'new') ...[
                                OutlinedButton(
                                  onPressed: () async {
                                    await ref
                                        .read(supabaseServiceProvider)
                                        .updateRequestStatus(r.id, 'approved');
                                    ref.invalidate(requestsProvider);
                                  },
                                  child: const Text('Одобрить'),
                                ),
                                OutlinedButton(
                                  onPressed: () async {
                                    await ref
                                        .read(supabaseServiceProvider)
                                        .updateRequestStatus(r.id, 'rejected');
                                    ref.invalidate(requestsProvider);
                                  },
                                  child: const Text('Отклонить'),
                                ),
                              ],
                              if (r.status == 'approved')
                                ElevatedButton.icon(
                                  onPressed: () async {
                                    final ok = await showConfirmDialog(
                                      context,
                                      title: 'Выдать по заявке?',
                                      message:
                                          'Со склада "${r.warehouseName}" будут списаны позиции заявки ${r.requestNumber}.',
                                    );
                                    if (!ok) return;
                                    try {
                                      await ref
                                          .read(supabaseServiceProvider)
                                          .issueEmployeeRequest(r.id, const Uuid().v4());
                                      invalidateAllWarehouseData(ref);
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Ошибка выдачи: $e')),
                                        );
                                      }
                                    }
                                  },
                                  icon: const Icon(Icons.outbox),
                                  label: const Text('Выдать со склада'),
                                ),
                            ],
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

  Color _statusColor(String status) {
    switch (status) {
      case 'approved':
        return AppColors.primary;
      case 'issued':
        return AppColors.success;
      case 'rejected':
        return AppColors.danger;
      default:
        return AppColors.warning;
    }
  }

  Future<void> _showCreateRequestDialog(BuildContext context, WidgetRef ref) async {
    final warehouses = ref.read(warehousesProvider).valueOrNull ?? [];
    final products = ref.read(catalogProvider).valueOrNull ?? [];
    if (warehouses.isEmpty || products.isEmpty) return;

    String selectedWh = warehouses.first.id;
    String selectedProd = products.first.id;
    final qtyCtrl = TextEditingController(text: '2');
    final commentCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Новая заявка на материалы'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey(selectedWh),
                  initialValue: selectedWh,
                  decoration: const InputDecoration(labelText: 'Склад'),
                  items: warehouses
                      .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setSt(() => selectedWh = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey(selectedProd),
                  initialValue: selectedProd,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Товар'),
                  items: products
                      .map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text('${p.sku} · ${p.name}', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setSt(() => selectedProd = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Количество'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commentCtrl,
                  decoration: const InputDecoration(labelText: 'Назначение / комментарий'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            ElevatedButton(
              onPressed: () async {
                final q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
                if (q <= 0) return;
                await ref.read(supabaseServiceProvider).createRequest(
                  warehouseId: selectedWh,
                  comment: commentCtrl.text.trim(),
                  items: [(productId: selectedProd, quantity: q)],
                );
                ref.invalidate(requestsProvider);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Отправить заявку'),
            ),
          ],
        ),
      ),
    );
  }
}
