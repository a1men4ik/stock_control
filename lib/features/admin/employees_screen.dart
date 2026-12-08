import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';

class EmployeesScreen extends ConsumerWidget {
  const EmployeesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final empAsync = ref.watch(employeesAccessProvider);
    final whs = ref.watch(warehousesProvider).valueOrNull ?? [];

    return empAsync.when(
      loading: () => const LoadingStateView(message: 'Загрузка прав сотрудников...'),
      error: (e, _) => ErrorStateView(
        error: e.toString(),
        onRetry: () => ref.invalidate(employeesAccessProvider),
      ),
      data: (rows) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(employeesAccessProvider),
        child: ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final row = rows[i];
            final userId = row['id'] as String;
            final role = UserRole.fromCode(row['role'] as String?);
            final accessList = ((row['warehouse_access'] as List?) ?? const [])
                .map((a) => a['warehouse_id'] as String)
                .toSet();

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
                        Text(row['full_name'] as String,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        Chip(label: Text(role.label, style: const TextStyle(fontSize: 12))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: whs.map((w) {
                        final has = role == UserRole.manager || accessList.contains(w.id);
                        return FilterChip(
                          label: Text(w.name),
                          selected: has,
                          onSelected: role == UserRole.manager
                              ? null
                              : (val) async {
                                  await ref.read(supabaseServiceProvider).toggleWarehouseAccess(
                                        userId: userId,
                                        warehouseId: w.id,
                                        grant: val,
                                      );
                                  ref.invalidate(employeesAccessProvider);
                                },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
