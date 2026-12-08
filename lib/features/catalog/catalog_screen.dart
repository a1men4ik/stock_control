import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/business_logic.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';
import '../warehouse/movement_form_sheet.dart';
import '../warehouse/scanner_screen.dart';

class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  String _search = '';
  String? _categoryId;
  bool _onlyDeficit = false;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final catalogAsync = ref.watch(catalogProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final warehousesAsync = ref.watch(warehousesProvider);
    final selectedWh = ref.watch(selectedWarehouseFilterProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Поиск по названию, артикулу, штрихкоду...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                ),
              ),
              SizedBox(
                width: 210,
                child: categoriesAsync.when(
                  data: (cats) => DropdownButtonFormField<String?>(
                    key: ValueKey(_categoryId),
                    initialValue: _categoryId,
                    decoration: const InputDecoration(labelText: 'Категория'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Все категории')),
                      ...cats.map((c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setState(() => _categoryId = v),
                  ),
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ),
              SizedBox(
                width: 220,
                child: warehousesAsync.when(
                  data: (whs) => DropdownButtonFormField<String?>(
                    key: ValueKey(selectedWh),
                    initialValue: selectedWh,
                    decoration: const InputDecoration(labelText: 'Склад'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Все склады')),
                      ...whs.map((w) => DropdownMenuItem<String?>(
                            value: w.id,
                            child: Text(w.name, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => ref.read(selectedWarehouseFilterProvider.notifier).state = v,
                  ),
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ),
              FilterChip(
                label: const Text('Дефицит / 0'),
                selected: _onlyDeficit,
                onSelected: (v) => setState(() => _onlyDeficit = v),
              ),
              if (profile != null && profile.role.canOperateStock)
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ScannerScreen()),
                    );
                  },
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Сканировать'),
                ),
            ],
          ),
        ),
        Expanded(
          child: catalogAsync.when(
            loading: () => const LoadingStateView(message: 'Загрузка каталога...'),
            error: (e, _) => ErrorStateView(
              error: e.toString(),
              onRetry: () => ref.invalidate(catalogProvider),
            ),
            data: (items) {
              final filtered = items.where((p) {
                if (_categoryId != null && p.categoryId != _categoryId) return false;
                if (_search.isNotEmpty) {
                  final match = p.name.toLowerCase().contains(_search) ||
                      p.sku.toLowerCase().contains(_search) ||
                      p.barcode.toLowerCase().contains(_search);
                  if (!match) return false;
                }
                if (_onlyDeficit) {
                  final qty = p.totalStock(selectedWh);
                  final minQ = p.minStock(selectedWh);
                  if (qty >= minQ && qty > 0) return false;
                }
                return true;
              }).toList();

              if (filtered.isEmpty) {
                return const EmptyStateView(
                  icon: Icons.search_off,
                  title: 'Товары не найдены',
                  subtitle: 'Измените параметры поиска или сбросьте фильтры.',
                );
              }

              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(catalogProvider),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final p = filtered[i];
                    final qty = p.totalStock(selectedWh);
                    final minQ = p.minStock(selectedWh);
                    final isZero = qty <= 0;
                    final isDef = !isZero && qty < minQ;

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: ListTile(
                        leading: _ProductThumb(imageUrl: p.imageUrl),
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${p.sku} · ШК: ${p.barcode} · ${p.categoryName}'
                          '${(profile?.role.canSeePrices ?? false) && p.purchasePrice != null ? ' · ${AppFormatters.money(p.purchasePrice!)}' : ''}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              AppFormatters.qty(qty, p.unit),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: isZero
                                    ? AppColors.danger
                                    : isDef
                                        ? AppColors.warning
                                        : AppColors.primary,
                              ),
                            ),
                            Text(
                              isZero
                                  ? 'Нет в наличии'
                                  : isDef
                                      ? 'Дефицит (мин. ${AppFormatters.qty(minQ)})'
                                      : 'В норме',
                              style: const TextStyle(fontSize: 11, color: AppColors.secondary),
                            ),
                          ],
                        ),
                        onTap: () => showProductDetailModal(context, ref, p),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ProductThumb extends StatelessWidget {
  final String? imageUrl;
  const _ProductThumb({this.imageUrl});

  @override
  Widget build(BuildContext context) {
    if (imageUrl != null && imageUrl!.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          imageUrl!,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _placeholder(),
        ),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
      );
}

Future<void> showProductDetailModal(
  BuildContext context,
  WidgetRef ref,
  ProductItem product,
) async {
  final profile = ref.read(currentProfileProvider).valueOrNull;
  final priceCtrl = TextEditingController(
    text: product.purchasePrice?.toStringAsFixed(0) ?? '',
  );

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _ProductThumb(imageUrl: product.imageUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('${product.sku} · Штрихкод: ${product.barcode}',
                          style: const TextStyle(color: AppColors.secondary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Категория: ${product.categoryName} · Ед. изм.: ${product.unit}'),
            if (profile?.role.canSeePrices ?? false) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Закупочная цена (₸)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: () async {
                      final val = double.tryParse(priceCtrl.text.replaceAll(',', '.'));
                      if (val == null || val < 0) return;
                      await ref.read(supabaseServiceProvider).updateProductPrice(product.id, val);
                      ref.invalidate(catalogProvider);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Закупочная цена обновлена')),
                        );
                      }
                    },
                    child: const Text('Сохранить цену'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            const Text('Остатки и места хранения по складам:',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (product.balances.isEmpty)
              const Text('Остатки отсутствуют', style: TextStyle(color: AppColors.secondary))
            else
              ...product.balances.map((b) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(b.warehouseName ?? b.warehouseId),
                    subtitle: Text('Место: ${b.storageLocation} · Мин.: ${AppFormatters.qty(b.minQuantity, product.unit)}'),
                    trailing: Text(
                      AppFormatters.qty(b.quantity, product.unit),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  )),
            if (profile != null && profile.role.canOperateStock) ...[
              const Divider(height: 24),
              const Text('Складские операции:',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _opBtn(ctx, context, product, MovementKind.receipt, 'Поступление', Icons.add_box_outlined),
                  _opBtn(ctx, context, product, MovementKind.issue, 'Выдача', Icons.outbox_outlined),
                  _opBtn(ctx, context, product, MovementKind.writeOff, 'Списание', Icons.delete_sweep_outlined),
                  _opBtn(ctx, context, product, MovementKind.returnOp, 'Возврат', Icons.assignment_return_outlined),
                  _opBtn(ctx, context, product, MovementKind.transfer, 'Перемещение', Icons.compare_arrows),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Widget _opBtn(
  BuildContext sheetCtx,
  BuildContext parentCtx,
  ProductItem product,
  MovementKind kind,
  String label,
  IconData icon,
) {
  return OutlinedButton.icon(
    icon: Icon(icon, size: 18),
    label: Text(label),
    onPressed: () {
      Navigator.pop(sheetCtx);
      showMovementFormSheet(parentCtx, product: product, initialKind: kind);
    },
  );
}
