import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warehousesAsync = ref.watch(warehousesProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final movementsAsync = ref.watch(movementsProvider);
    final selectedWh = ref.watch(selectedWarehouseFilterProvider);
    final selectedDays = ref.watch(selectedPeriodDaysProvider);

    return RefreshIndicator(
      onRefresh: () async => invalidateAllWarehouseData(ref),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Фильтры по складу и периоду
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: warehousesAsync.when(
                      data: (whs) => DropdownButtonFormField<String?>(
                        key: ValueKey(selectedWh),
                        initialValue: selectedWh,
                        decoration: const InputDecoration(labelText: 'Склад'),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Все склады'),
                          ),
                          ...whs.map((w) => DropdownMenuItem<String?>(
                                value: w.id,
                                child: Text(w.name, overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (val) => ref
                            .read(selectedWarehouseFilterProvider.notifier)
                            .state = val,
                      ),
                      loading: () => const LinearProgressIndicator(),
                      error: (_, __) => const Text('Ошибка складов'),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey(selectedDays),
                      initialValue: selectedDays,
                      decoration: const InputDecoration(labelText: 'Период графика'),
                      items: const [
                        DropdownMenuItem(value: 7, child: Text('7 дней')),
                        DropdownMenuItem(value: 14, child: Text('14 дней')),
                        DropdownMenuItem(value: 30, child: Text('30 дней')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          ref.read(selectedPeriodDaysProvider.notifier).state = val;
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // KPI карточки + график
          summaryAsync.when(
            loading: () => const LoadingStateView(message: 'Расчёт аналитики из базы...'),
            error: (err, _) => ErrorStateView(
              error: err.toString(),
              onRetry: () => ref.invalidate(dashboardSummaryProvider),
            ),
            data: (summary) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 900 ? 4 : 2;
                    final cardWidth = (box.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _KpiCard(
                          width: cardWidth,
                          title: 'Стоимость запасов',
                          value: AppFormatters.money(summary.totalValue),
                          color: AppColors.primary,
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'Позиций',
                          value: '${summary.totalPositions}',
                          color: const Color(0xFF0F172A),
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'К закупке',
                          value: '${summary.toPurchase}',
                          color: AppColors.warning,
                        ),
                        _KpiCard(
                          width: cardWidth,
                          title: 'Нет в наличии',
                          value: '${summary.outOfStock}',
                          color: AppColors.danger,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Движение товаров (приход / расход)',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: const [
                            _LegendDot(color: AppColors.primary, label: 'Приход'),
                            SizedBox(width: 16),
                            _LegendDot(color: AppColors.secondary, label: 'Расход'),
                          ],
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 220,
                          child: _MovementBarChart(series: summary.series),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          const Text(
            'Последние операции',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          movementsAsync.when(
            loading: () => const LoadingStateView(),
            error: (e, _) => ErrorStateView(
              error: e.toString(),
              onRetry: () => ref.invalidate(movementsProvider),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const EmptyStateView(
                  icon: Icons.history,
                  title: 'Операций нет',
                  subtitle: 'За выбранный фильтр движения отсутствуют.',
                );
              }
              final recent = items.take(10).toList();
              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Column(
                  children: recent
                      .map((m) => ListTile(
                            leading: CircleAvatar(
                              backgroundColor: AppColors.primary.withAlpha(25),
                              child: const Icon(Icons.sync_alt, color: AppColors.primary, size: 18),
                            ),
                            title: Text('${m.typeLabel}: ${m.productName}'),
                            subtitle: Text(
                              '${m.authorName} · ${AppFormatters.dateTime(m.createdAt)}',
                            ),
                            trailing: Text(
                              AppFormatters.qty(m.quantity, m.productUnit),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ))
                      .toList(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final double width;
  final String title;
  final String value;
  final Color color;

  const _KpiCard({
    required this.width,
    required this.title,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: AppColors.secondary, fontSize: 13)),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.secondary)),
      ],
    );
  }
}

class _MovementBarChart extends StatelessWidget {
  final List<DashboardDayPoint> series;
  const _MovementBarChart({required this.series});

  @override
  Widget build(BuildContext context) {
    if (series.isEmpty) {
      return const Center(child: Text('Нет данных за период'));
    }
    final display = series.length > 7 ? series.sublist(series.length - 7) : series;
    double maxY = 10;
    for (final p in display) {
      if (p.incoming > maxY) maxY = p.incoming;
      if (p.outgoing > maxY) maxY = p.outgoing;
    }

    return BarChart(
      BarChartData(
        maxY: maxY * 1.2,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 38)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (val, _) {
                final idx = val.toInt();
                if (idx < 0 || idx >= display.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(display[idx].label, style: const TextStyle(fontSize: 12)),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(display.length, (i) {
          final item = display[i];
          return BarChartGroupData(
            x: i,
            barsSpace: 4,
            barRods: [
              BarChartRodData(
                toY: item.incoming,
                color: AppColors.primary,
                width: 12,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
              BarChartRodData(
                toY: item.outgoing,
                color: AppColors.secondary.withAlpha(170),
                width: 12,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ],
          );
        }),
      ),
    );
  }
}
