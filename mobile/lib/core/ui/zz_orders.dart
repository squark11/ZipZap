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

/// Kolejność statusów w osi czasu zamówienia (E3-5; przeniesione z ekranu śledzenia do core/ui).
const orderStepFlow = ['Placed', 'Confirmed', 'Picking', 'ReadyForPickup', 'InDelivery', 'Delivered'];

const orderStepLabels = {
  'Placed': 'Złożone',
  'Confirmed': 'Potwierdzone',
  'Picking': 'Kompletowane',
  'ReadyForPickup': 'Spakowane',
  'InDelivery': 'W dostawie',
  'Delivered': 'Dostarczone',
};

/// Ikona z zestawu marki dla każdego kroku osi statusów.
const orderStepIcons = {
  'Placed': 'orders',
  'Confirmed': 'check',
  'Picking': 'cart',
  'ReadyForPickup': 'package',
  'InDelivery': 'delivery',
  'Delivered': 'check_circle',
};

/// Oś statusów zamówienia (ilustrowana ikonami kroków; aktywny „pulsuje”).
class OrderTimeline extends StatelessWidget {
  final String currentStatus;

  /// Znaczniki czasu przejść (status → kiedy). Pokazywane przy zrobionych krokach.
  final Map<String, DateTime> timestamps;

  const OrderTimeline({super.key, required this.currentStatus, this.timestamps = const {}});

  @override
  Widget build(BuildContext context) {
    // Delivered/Completed to stany końcowe — cała oś „zrobiona”, bez pulsu.
    final terminal = currentStatus == 'Delivered' || currentStatus == 'Completed';
    var currentIndex = orderStepFlow.indexOf(currentStatus);
    if (currentStatus == 'Completed') currentIndex = orderStepFlow.length - 1;
    // Zmiana statusu podczas odświeżania: kolory węzłów i łączników przechodzą płynnie (przy „ogranicz ruch" — od razu).
    final duration = ZzMotion.of(context, ZzMotion.slow);
    return Column(
      children: List.generate(orderStepFlow.length, (i) {
        final step = orderStepFlow[i];
        final done = terminal ? i <= currentIndex : i < currentIndex;
        final current = terminal ? false : i == currentIndex;
        final reached = done || current;
        final isLast = i == orderStepFlow.length - 1;

        final fill = current ? context.zz.brandStrong : (done ? context.zz.success : context.zz.surface);
        final border = current ? context.zz.brandStrong : (done ? context.zz.success : context.zz.border);
        final iconColor = reached ? context.zz.onBrand : context.zz.textMuted;
        final ts = timestamps[step];

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  _StatusNode(
                    icon: orderStepIcons[step]!,
                    fill: fill,
                    border: border,
                    iconColor: iconColor,
                    pulse: current,
                  ),
                  if (!isLast)
                    Expanded(
                      child: AnimatedContainer(
                        duration: duration,
                        curve: ZzMotion.enter,
                        width: 2,
                        color: done ? context.zz.success : context.zz.border,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 22, top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: duration,
                      style: DefaultTextStyle.of(context).style.copyWith(
                        fontWeight: reached ? FontWeight.w600 : FontWeight.w400,
                        color: current ? context.zz.brandStrong : (done ? context.zz.text : context.zz.textMuted),
                      ),
                      child: Text(orderStepLabels[step]!),
                    ),
                    if (done && ts != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(shortTime(ts), style: TextStyle(color: context.zz.textMuted, fontSize: 12)),
                      ),
                    if (current)
                      Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Text('W trakcie', style: TextStyle(color: context.zz.brandStrong, fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

/// Węzeł osi statusów: kółko z ikoną kroku; aktywny „pulsuje”.
class _StatusNode extends StatefulWidget {
  final String icon;
  final Color fill;
  final Color border;
  final Color iconColor;
  final bool pulse;
  const _StatusNode({
    required this.icon,
    required this.fill,
    required this.border,
    required this.iconColor,
    required this.pulse,
  });

  @override
  State<_StatusNode> createState() => _StatusNodeState();
}

class _StatusNodeState extends State<_StatusNode> with TickerProviderStateMixin {
  AnimationController? _c;

  // Zegar pulsu powstaje tylko, gdy węzeł jest bieżący i system nie ogranicza ruchu; przy „ogranicz ruch”
  // nie ma zegara (a nie tylko ukryty efekt), więc nic nie pracuje w tle.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _StatusNode old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final want = widget.pulse && !ZzMotion.reduced(context);
    if (want && _c == null) {
      _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
    } else if (!want && _c != null) {
      _c!.dispose();
      _c = null;
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const size = 30.0;
    final circle = AnimatedContainer(
      duration: ZzMotion.of(context, ZzMotion.slow),
      curve: ZzMotion.enter,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: widget.fill,
        shape: BoxShape.circle,
        border: Border.all(color: widget.border, width: 2),
      ),
      child: Center(child: ZzIcon(widget.icon, size: 16, color: widget.iconColor)),
    );
    // Pulsowanie to wskaźnik „trwa", nie przejście; przy „ogranicz ruch" węzeł jest statyczny.
    if (_c == null) return SizedBox(width: size, height: size, child: circle);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: _c!,
            builder: (_, _) {
              final t = _c!.value;
              return Container(
                width: size + size * t,
                height: size + size * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Pomarańcz marki (249,115,22) z zanikającą przezroczystością.
                  color: Color.fromRGBO(249, 115, 22, (1 - t) * 0.30),
                ),
              );
            },
          ),
          circle,
        ],
      ),
    );
  }
}
