import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/util/format.dart';
import '../../core/widgets/notifications_bell.dart';
import '../../core/widgets/states.dart';
import '../../models/notification.dart';

final notificationsProvider = FutureProvider.autoDispose<List<AppNotification>>(
  (ref) => ref.read(notificationsRepositoryProvider).listMine(),
);

IconData _iconFor(String template) => switch (template) {
  'customer.welcome' => Icons.waving_hand_outlined,
  'order.placed' => Icons.receipt_long_outlined,
  'payment.authorized' => Icons.verified_outlined,
  'order.ready' => Icons.inventory_2_outlined,
  'order.in_delivery' => Icons.local_shipping_outlined,
  'order.delivered' => Icons.check_circle_outline,
  _ => Icons.notifications_none,
};

/// Powiadomienia (E3-7): sekcje Nowe / Wcześniejsze, karta z opisem; dotknięcie oznacza jako przeczytane
/// i otwiera zamówienie, którego dotyczy (numer z danych powiadomienia).
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const ZzBackOrClose(fallback: '/account'),
        title: const Text('Powiadomienia'),
      ),
      body: items.when(
        skipLoadingOnRefresh: true,
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(
          message: e is ApiException && e.message.isNotEmpty
              ? e.message
              : 'Nie udało się wczytać powiadomień. Sprawdź połączenie i spróbuj ponownie.',
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyView(
              icon: Icons.notifications_none,
              title: 'Brak powiadomień',
              subtitle: 'Tu pojawią się informacje o Twoich zamówieniach.',
            );
          }
          final fresh = list.where((n) => !n.isRead).toList();
          final older = list.where((n) => n.isRead).toList();
          return RefreshIndicator(
            color: context.zz.brandStrong,
            onRefresh: () => ref.refresh(notificationsProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, ZzSpace.xxl),
              children: [
                if (fresh.isNotEmpty) ..._section(context, ref, 'Nowe', fresh),
                if (older.isNotEmpty) ..._section(context, ref, fresh.isEmpty ? 'Wszystkie' : 'Wcześniejsze', older),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _section(BuildContext context, WidgetRef ref, String title, List<AppNotification> list) => [
    Semantics(header: true, child: ZzSectionHeader(title: title)),
    const SizedBox(height: ZzSpace.sm),
    for (final n in list) ...[
      ZzNotificationCard(
        icon: _iconFor(n.template),
        title: n.title,
        detail: n.detail,
        time: shortDateTime(n.createdAtUtc),
        unread: !n.isRead,
        onTap: (n.isRead && n.orderId == null) ? null : () => _open(context, ref, n),
      ),
      const SizedBox(height: ZzSpace.sm),
    ],
    const SizedBox(height: ZzSpace.sm),
  ];

  Future<void> _open(BuildContext context, WidgetRef ref, AppNotification n) async {
    final orderId = n.orderId;
    if (!n.isRead) {
      try {
        await ref.read(notificationsRepositoryProvider).markRead(n.id);
        ref.invalidate(notificationsProvider);
        ref.invalidate(unreadCountProvider); // dzwonek i licznik w Koncie
      } catch (_) {
        // Nieudane oznaczenie nie blokuje przejścia do zamówienia; spróbujemy przy następnym dotknięciu.
      }
    }
    if (orderId != null && context.mounted) context.push('/orders/$orderId');
  }
}
