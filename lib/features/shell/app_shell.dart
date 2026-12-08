import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_widgets.dart';
import '../../models/models.dart';
import '../../providers/app_providers.dart';
import '../admin/employees_screen.dart';
import '../catalog/catalog_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../inventory/inventory_screen.dart';
import '../procurement/procurement_screen.dart';
import '../requests/requests_screen.dart';
import '../warehouse/movements_history_screen.dart';
import '../warehouse/scanner_screen.dart';

class _NavTarget {
  final String label;
  final IconData icon;
  final Widget screen;
  const _NavTarget(this.label, this.icon, this.screen);
}

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _selectedIndex = 0;
  RealtimeChannel? _channel;
  bool _wasOffline = false;

  @override
  void initState() {
    super.initState();
    _subscribeRealtime();
  }

  void _subscribeRealtime() {
    final client = ref.read(supabaseClientProvider);
    _channel = client
        .channel('stockcontrol_live')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_balances',
          callback: (_) => _refreshData(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_movements',
          callback: (_) => _refreshData(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'requests',
          callback: (_) => _refreshData(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'purchase_orders',
          callback: (_) => _refreshData(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'inventory_sessions',
          callback: (_) => _refreshData(),
        )
        .subscribe((status, [error]) {
          if (status == RealtimeSubscribeStatus.subscribed && mounted) {
            _refreshData();
          }
        });
  }

  void _refreshData() {
    if (!mounted) return;
    invalidateAllWarehouseData(ref);
  }

  @override
  void dispose() {
    if (_channel != null) {
      ref.read(supabaseClientProvider).removeChannel(_channel!);
    }
    super.dispose();
  }

  List<_NavTarget> _targetsForRole(UserRole role) {
    switch (role) {
      case UserRole.manager:
        return [
          const _NavTarget('Дашборд', Icons.analytics_outlined, DashboardScreen()),
          const _NavTarget('Каталог', Icons.inventory_2_outlined, CatalogScreen()),
          const _NavTarget('Операции', Icons.swap_horiz_rounded, MovementsHistoryScreen()),
          const _NavTarget('Закупки', Icons.shopping_cart_outlined, ProcurementScreen()),
          const _NavTarget('Инвентар.', Icons.fact_check_outlined, InventoryScreen()),
          const _NavTarget('Заявки', Icons.assignment_outlined, RequestsScreen()),
          const _NavTarget('Доступ', Icons.manage_accounts_outlined, EmployeesScreen()),
        ];
      case UserRole.storekeeper:
        return [
          const _NavTarget('Каталог', Icons.inventory_2_outlined, CatalogScreen()),
          const _NavTarget('Сканер', Icons.qr_code_scanner_rounded, ScannerScreen()),
          const _NavTarget('Операции', Icons.swap_horiz_rounded, MovementsHistoryScreen()),
          const _NavTarget('Заявки', Icons.assignment_outlined, RequestsScreen()),
          const _NavTarget('Инвентар.', Icons.fact_check_outlined, InventoryScreen()),
        ];
      case UserRole.buyer:
        return [
          const _NavTarget('Закупки', Icons.shopping_cart_outlined, ProcurementScreen()),
          const _NavTarget('Каталог', Icons.inventory_2_outlined, CatalogScreen()),
          const _NavTarget('Движения', Icons.swap_horiz_rounded, MovementsHistoryScreen()),
        ];
      case UserRole.employee:
        return [
          const _NavTarget('Мои заявки', Icons.assignment_outlined, RequestsScreen()),
          const _NavTarget('Каталог', Icons.inventory_2_outlined, CatalogScreen()),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(currentProfileProvider);
    final isOnlineAsync = ref.watch(isOnlineProvider);

    ref.listen<AsyncValue<bool>>(isOnlineProvider, (prev, next) {
      final online = next.valueOrNull ?? true;
      if (!online) {
        _wasOffline = true;
      } else if (_wasOffline && online) {
        _wasOffline = false;
        _refreshData();
      }
    });

    return profileAsync.when(
      loading: () => const Scaffold(body: LoadingStateView(message: 'Загрузка профиля...')),
      error: (err, _) => Scaffold(
        body: ErrorStateView(
          error: err.toString(),
          onRetry: () => ref.invalidate(currentProfileProvider),
        ),
      ),
      data: (profile) {
        if (profile == null) {
          return Scaffold(
            body: ErrorStateView(
              error: 'Профиль пользователя не найден в таблице profiles.',
              onRetry: () => ref.invalidate(currentProfileProvider),
            ),
          );
        }

        final targets = _targetsForRole(profile.role);
        final safeIndex = _selectedIndex >= targets.length ? 0 : _selectedIndex;
        final online = isOnlineAsync.valueOrNull ?? true;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 800;

            final appBar = AppBar(
              title: Row(
                children: [
                  const Icon(Icons.inventory_2_rounded, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      targets[safeIndex].label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              actions: [
                Chip(
                  label: Text(
                    '${profile.fullName} · ${profile.role.label}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  backgroundColor: AppColors.background,
                ),
                IconButton(
                  tooltip: 'Обновить данные',
                  icon: const Icon(Icons.refresh),
                  onPressed: _refreshData,
                ),
                IconButton(
                  tooltip: 'Выйти',
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    final ok = await showConfirmDialog(
                      context,
                      title: 'Выход из аккаунта',
                      message: 'Вы уверены, что хотите завершить сессию?',
                      confirmLabel: 'Выйти',
                    );
                    if (ok) {
                      await ref.read(supabaseServiceProvider).signOut();
                    }
                  },
                ),
                const SizedBox(width: 8),
              ],
            );

            final content = Column(
              children: [
                if (!online) OfflineBanner(onRetry: _refreshData),
                Expanded(child: targets[safeIndex].screen),
              ],
            );

            if (isWide) {
              return Scaffold(
                appBar: appBar,
                body: Row(
                  children: [
                    NavigationRail(
                      selectedIndex: safeIndex,
                      onDestinationSelected: (i) => setState(() => _selectedIndex = i),
                      labelType: NavigationRailLabelType.all,
                      backgroundColor: AppColors.surface,
                      destinations: targets
                          .map((t) => NavigationRailDestination(
                                icon: Icon(t.icon),
                                label: Text(t.label),
                              ))
                          .toList(),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                ),
              );
            }

            // Mobile bottom NavigationBar (max 5 items cleanly or scrollable)
            final mobileTargets = targets.length > 5 ? targets.sublist(0, 5) : targets;
            final mobileIndex = safeIndex >= mobileTargets.length ? 0 : safeIndex;

            return Scaffold(
              appBar: appBar,
              drawer: targets.length > 5
                  ? Drawer(
                      child: ListView(
                        children: [
                          DrawerHeader(
                            decoration: const BoxDecoration(color: AppColors.primary),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                const Text('StockControl',
                                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text('${profile.fullName} (${profile.role.label})',
                                    style: const TextStyle(color: Colors.white70)),
                              ],
                            ),
                          ),
                          for (var i = 0; i < targets.length; i++)
                            ListTile(
                              leading: Icon(targets[i].icon),
                              title: Text(targets[i].label),
                              selected: i == safeIndex,
                              onTap: () {
                                Navigator.pop(context);
                                setState(() => _selectedIndex = i);
                              },
                            ),
                        ],
                      ),
                    )
                  : null,
              body: content,
              bottomNavigationBar: NavigationBar(
                selectedIndex: mobileIndex,
                onDestinationSelected: (i) => setState(() => _selectedIndex = i),
                destinations: mobileTargets
                    .map((t) => NavigationDestination(
                          icon: Icon(t.icon),
                          label: t.label,
                        ))
                    .toList(),
              ),
            );
          },
        );
      },
    );
  }
}
