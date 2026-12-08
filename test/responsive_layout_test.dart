import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/core/theme/app_theme.dart';
import 'package:stock_control/core/widgets/state_widgets.dart';

void main() {
  testWidgets('Адаптивный каркас и состояния экрана без переполнения на 360x800 и 1280x800',
      (tester) async {
    Future<void> pumpAtSize(Size size) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 800;
              const body = Column(
                children: [
                  OfflineBanner(),
                  Expanded(
                    child: EmptyStateView(
                      icon: Icons.inventory_2_outlined,
                      title: 'Список пуст',
                      subtitle: 'Создайте операцию или измените фильтр.',
                    ),
                  ),
                ],
              );
              if (isWide) {
                return Scaffold(
                  body: Row(
                    children: [
                      NavigationRail(
                        selectedIndex: 0,
                        destinations: const [
                          NavigationRailDestination(icon: Icon(Icons.dashboard), label: Text('Дашборд')),
                          NavigationRailDestination(icon: Icon(Icons.inventory), label: Text('Каталог')),
                        ],
                      ),
                      const Expanded(child: body),
                    ],
                  ),
                );
              }
              return Scaffold(
                body: body,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: 0,
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.dashboard), label: 'Дашборд'),
                    NavigationDestination(icon: Icon(Icons.inventory), label: 'Каталог'),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpAtSize(const Size(360, 800));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.takeException(), isNull);

    await pumpAtSize(const Size(1280, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
