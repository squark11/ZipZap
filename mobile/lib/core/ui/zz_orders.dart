import 'package:flutter/material.dart';

import '../../models/order.dart';
import '../theme/zz_theme.dart';
import '../util/format.dart';
import '../widgets/states.dart';
import '../widgets/zz_icon.dart';
import 'zz_cart_bar.dart';

/// Linia terminu na liście i karcie: „Dostawa: Dziś, 13:00–15:00", po dostawie „Dostarczono 28.11 14:02".
String orderWhenLabel(Order o) {
  final delivered = o.deliveredAtUtc;
  if (!o.isActive && delivered != null) return 'Dostarczono ${shortDateTime(delivered)}';
  final window = o.deliveryWindowLabel;
  if (window != null && o.status != 'Cancelled') return 'Dostawa: $window';
  return 'Złożono ${shortDateTime(o.placedAtUtc)}';
}

/// Karta zamówienia na liście „Zamówienia" (E3-5): sklep + status, termin dostawy, liczba produktów i kwota.
class ZzOrderCard extends StatelessWidget {
  final Order order;
  final VoidCallback? onTap;

  const ZzOrderCard({super.key, required this.order, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final o = order;
    final store = o.storeName ?? 'Zamówienie nr ${o.id.substring(0, 8)}';
    final when = orderWhenLabel(o);
    final summary = '${ZzCartBar.productsLabel(o.itemCount)} · ${zl(o.total)}';
    final pill = StatusPill(o.status);
    return Semantics(
      button: onTap != null,
      label: [
        store,
        'status: ${StatusPill.labelOf(o.status)}',
        when,
        summary,
        if (o.isTestOrder) 'zamówienie testowe',
      ].join(', '),
      excludeSemantics: true,
      child: Material(
        color: p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZzRadius.card),
          side: BorderSide(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(ZzSpace.lg, 14, ZzSpace.md, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              store,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ),
                          const SizedBox(width: ZzSpace.sm),
                          pill,
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          ZzIcon('clock', size: 14, color: o.isActive ? p.brandStrong : p.textMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              when,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: o.isActive ? p.text : p.textMuted,
                                fontWeight: o.isActive ? FontWeight.w600 : FontWeight.w400,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.textMuted, fontSize: 13),
                            ),
                          ),
                          if (o.isTestOrder) ...[
                            const SizedBox(width: ZzSpace.sm),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: p.brandTint,
                                borderRadius: BorderRadius.circular(ZzRadius.pill),
                              ),
                              child: Text(
                                'Testowe',
                                style: TextStyle(color: p.brandStrong, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: ZzSpace.xs),
                Icon(Icons.chevron_right, color: p.textMuted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ton karty statusu: w toku (marka), zakończone sukcesem, anulowane.
enum OrderTone { active, done, cancelled }

/// Karta bieżącego statusu na ekranie śledzenia (E3-5): nagłówek statusu (płynna zmiana; czytnik ekranu ogłasza
/// nowy status) + termin dostawy jako najważniejsza informacja.
class ZzDeliveryCard extends StatelessWidget {
  /// Klucz zmiany (status) — nowa wartość uruchamia przejście nagłówka.
  final String statusKey;
  final String headline;
  final String detail;

  final OrderTone tone;
  final String? windowLabel;
  final String? roundLabel;

  /// Ikona bieżącego kroku (z zestawu marki); domyślnie wg tonu.
  final String? icon;

  const ZzDeliveryCard({
    super.key,
    required this.statusKey,
    required this.headline,
    required this.detail,
    this.tone = OrderTone.active,
    this.windowLabel,
    this.roundLabel,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final (bg, fg, toneIcon) = switch (tone) {
      OrderTone.done => (p.successTint, p.success, 'check_circle'),
      OrderTone.cancelled => (p.dangerTint, p.danger, 'x_circle'),
      OrderTone.active => (p.brandTint, p.brandStrong, 'delivery'),
    };
    final duration = ZzMotion.of(context, ZzMotion.slow);
    return AnimatedContainer(
      duration: duration,
      curve: ZzMotion.enter,
      padding: const EdgeInsets.all(ZzSpace.lg),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(ZzRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            label: detail.isEmpty ? headline : '$headline. $detail',
            excludeSemantics: true,
            child: AnimatedSwitcher(
              duration: duration,
              switchInCurve: ZzMotion.enter,
              switchOutCurve: ZzMotion.exit,
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: Row(
                key: ValueKey('delivery-card-$statusKey'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
                    child: Center(child: ZzIcon(icon ?? toneIcon, size: 22, color: fg)),
                  ),
                  const SizedBox(width: ZzSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 18, height: 1.25),
                        ),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(detail, style: TextStyle(color: p.text, fontSize: 14, height: 1.35)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (windowLabel != null) ...[
            const SizedBox(height: ZzSpace.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: ZzSpace.md, vertical: 10),
              decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(ZzRadius.field)),
              child: Row(
                children: [
                  ZzIcon('clock', size: 18, color: p.brandStrong),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Termin dostawy', style: TextStyle(color: p.textMuted, fontSize: 12)),
                        Text(
                          windowLabel!,
                          style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                        if (roundLabel != null)
                          Text('Zakupy w sklepie: $roundLabel', style: TextStyle(color: p.textMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
