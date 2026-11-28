import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/states.dart';
import '../../models/order.dart';

final myOrdersProvider = FutureProvider.autoDispose<List<Order>>(
  (ref) => ref.read(orderingRepositoryProvider).listMyOrders(),
);

/// Zakładka „Zamówienia" (E3-5): najpierw zamówienia w toku, potem wcześniejsze. Karta pokazuje sklep, status,
/// termin dostawy oraz liczbę produktów i kwotę.
class MyOrdersScreen extends ConsumerWidget {
  const MyOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(myOrdersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Zamówienia')),
      body: orders.when(
        skipLoadingOnRefresh: true,
        loading: () => const OrderListSkeleton(),
        error: (e, _) => ErrorView(
          message: e is ApiException && e.message.isNotEmpty
              ? e.message
              : 'Nie udało się wczytać zamówień. Sprawdź połączenie i spróbuj ponownie.',
          onRetry: () => ref.invalidate(myOrdersProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return EmptyView(
              svgAsset: 'assets/svg/illustrations/state_no_orders.svg',
              icon: Icons.receipt_long_outlined,
              title: 'Nie masz jeszcze zamówień',
              subtitle: 'Złożone zamówienia i ich status znajdziesz tutaj.',
              action: ElevatedButton(onPressed: () => context.go('/stores'), child: const Text('Zacznij zakupy')),
            );
          }
          final active = list.where((o) => o.isActive).toList();
          final past = list.where((o) => !o.isActive).toList();
          return RefreshIndicator(
            color: context.zz.brandStrong,
            onRefresh: () => ref.refresh(myOrdersProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, ZzSpace.xxl),
              children: [
                if (active.isNotEmpty) ..._section(context, ref, 'W toku', active),
                if (past.isNotEmpty)
                  ..._section(context, ref, active.isEmpty ? 'Twoje zamówienia' : 'Wcześniejsze', past),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _section(BuildContext context, WidgetRef ref, String title, List<Order> orders) => [
    Semantics(header: true, child: ZzSectionHeader(title: title)),
    const SizedBox(height: ZzSpace.sm),
    for (final o in orders) ...[
      ZzOrderCard(
        order: o,
        onTap: () async {
          await context.push('/orders/${o.id}');
          // Status mógł się zmienić podczas śledzenia — po powrocie lista ma być aktualna.
          if (context.mounted) ref.invalidate(myOrdersProvider);
        },
      ),
      const SizedBox(height: ZzSpace.sm),
    ],
    const SizedBox(height: ZzSpace.sm),
  ];
}
