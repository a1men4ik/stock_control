import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../providers/app_providers.dart';

class MovementsHistoryScreen extends ConsumerStatefulWidget {
  const MovementsHistoryScreen({super.key});

  @override
  ConsumerState<MovementsHistoryScreen> createState() => _MovementsHistoryScreenState();
}

class _MovementsHistoryScreenState extends ConsumerState<MovementsHistoryScreen> {
  String? _typeFilter;

  @override
  Widget build(BuildContext context) {
    final movementsAsync = ref.watch(movementsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(null, 'Все'),
                _chip('receipt', 'Поступление'),
                _chip('issue', 'Выдача'),
                _chip('write_off', 'Списание'),
                _chip('return', 'Возврат'),
                _chip('transfer', 'Перемещение'),
                _chip('adjustment', 'Корректировка'),
              ],
            ),
          ),
        ),
        Expanded(
          child: movementsAsync.when(
            loading: () => const LoadingStateView(message: 'Загрузка журнала операций...'),
            error: (e, _) => ErrorStateView(
              error: e.toString(),
              onRetry: () => ref.invalidate(movementsProvider),
            ),
            data: (items) {
              final filtered = _typeFilter == null
                  ? items
                  : items.where((m) => m.type == _typeFilter).toList();
              if (filtered.isEmpty) {
                return const EmptyStateView(
                  icon: Icons.swap_horiz,
                  title: 'Движений не найдено',
                  subtitle: 'Измените фильтр типа операции или выберите другой склад.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(movementsProvider),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final m = filtered[i];
                    final routeStr = [
                      if (m.warehouseFromName != null) 'из ${m.warehouseFromName}',
                      if (m.warehouseToName != null) 'в ${m.warehouseToName}',
                    ].join(' ');
                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: ListTile(
                        title: Text('${m.typeLabel} · ${m.productName}',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '$routeStr\nАвтор: ${m.authorName} · ${AppFormatters.dateTime(m.createdAt)}'
                          '${m.recipient != null ? ' · Получатель: ${m.recipient}' : ''}'
                          '${m.reason != null ? ' · ${m.reason}' : ''}',
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          AppFormatters.qty(m.quantity, m.productUnit),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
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

  Widget _chip(String? code, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _typeFilter == code,
        onSelected: (_) => setState(() => _typeFilter = code),
      ),
    );
  }
}
