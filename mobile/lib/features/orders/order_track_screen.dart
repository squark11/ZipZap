import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/util/format.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/test_order_banner.dart';
import '../../core/widgets/zz_icon.dart';
import '../../models/order.dart';
import 'order_status_copy.dart';

/// Kolejność statusów w osi czasu zamówienia.
const _statusFlow = ['Placed', 'Confirmed', 'Picking', 'ReadyForPickup', 'InDelivery', 'Delivered'];

const _statusLabels = {
  'Placed': 'Złożone',
  'Confirmed': 'Potwierdzone',
  'Picking': 'Kompletowane',
  'ReadyForPickup': 'Spakowane',
  'InDelivery': 'W dostawie',
  'Delivered': 'Dostarczone',
};

/// Ikona z zestawu marki dla każdego kroku osi statusów.
const _statusIcons = {
  'Placed': 'orders',
  'Confirmed': 'check',
  'Picking': 'cart',
  'ReadyForPickup': 'package',
  'InDelivery': 'delivery',
  'Delivered': 'check_circle',
};

class OrderTrackScreen extends ConsumerStatefulWidget {
  final String orderId;

  /// Odstęp odświeżania statusu (testy skracają).
  final Duration pollEvery;
  const OrderTrackScreen({super.key, required this.orderId, this.pollEvery = const Duration(seconds: 5)});

  @override
  ConsumerState<OrderTrackScreen> createState() => _OrderTrackScreenState();
}

class _OrderTrackScreenState extends ConsumerState<OrderTrackScreen> {
  Order? _order;
  String? _error;
  bool _loading = true;

  /// Ciche odświeżenie nie powiodło się — zostają dane z ostatniego udanego odczytu, z dopiskiem.
  bool _stale = false;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  bool get _finished => _order != null && !_order!.isActive;

  @override
  void initState() {
    super.initState();
    _load();
    _startPolling();
    // W tle nie odpytujemy serwera (bateria, transfer); po powrocie — od razu świeży status.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_finished) return;
        _load(silent: true);
        _startPolling();
      },
      onHide: _stopPolling,
    );
  }

  void _startPolling() {
    _timer?.cancel();
    if (_finished) return;
    _timer = Timer.periodic(widget.pollEvery, (_) => _load(silent: true));
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopPolling();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final o = await ref.read(orderingRepositoryProvider).getOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = o;
        _loading = false;
        _error = null;
        _stale = false;
      });
      if (!o.isActive) _stopPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (silent && _order != null) {
          _stale = true;
        } else if (_order == null) {
          _error = e is ApiException && e.message.isNotEmpty
              ? e.message
              : 'Nie udało się wczytać zamówienia. Sprawdź połączenie i spróbuj ponownie.';
        } else {
          _stale = true;
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPop = GoRouter.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Zamówienie'),
        leading: canPop
            ? const BackButton()
            : IconButton(icon: const Icon(Icons.close), tooltip: 'Zamknij', onPressed: () => context.go('/stores')),
      ),
      body: _loading
          ? const LoadingView()
          : _order == null
          ? ErrorView(
              message: _error ?? 'Nie udało się wczytać zamówienia.',
              onRetry: () {
                setState(() => _loading = true);
                _load();
              },
            )
          : _body(_order!),
    );
  }

  Widget _body(Order o) {
    final p = context.zz;
    final copy = orderStatusCopy(o);
    final cancelled = o.status == 'Cancelled';
    // Znaczniki czasu przejść: „Placed" = złożenie, reszta z historii statusów.
    final timestamps = <String, DateTime>{'Placed': o.placedAtUtc};
    for (final h in o.history) {
      timestamps[h.toStatus] = h.changedAtUtc;
    }
    final titleStyle = Theme.of(context).textTheme.titleMedium;
    return RefreshIndicator(
      color: p.brandStrong,
      onRefresh: () => _load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.sm, ZzSpace.screen, ZzSpace.xxl),
        children: [
          ZzDeliveryCard(
            statusKey: o.status,
            headline: copy.headline,
            detail: copy.detail,
            tone: copy.tone,
            windowLabel: cancelled ? null : o.deliveryWindowLabel,
            roundLabel: o.isActive ? o.purchasingRound?.label : null,
            icon: o.isActive ? _statusIcons[o.status] : null,
          ),
          if (_stale) ...[
            const SizedBox(height: ZzSpace.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                'Nie udało się odświeżyć statusu — spróbujemy ponownie za chwilę.',
                style: TextStyle(color: p.textMuted, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: ZzSpace.sm),
          Text(
            [?o.storeName, 'nr ${o.id.substring(0, 8)}', 'złożono ${shortDateTime(o.placedAtUtc)}'].join(' · '),
            style: TextStyle(color: p.textMuted, fontSize: 13),
          ),
          if (!cancelled) ...[
            const SizedBox(height: ZzSpace.xl),
            Semantics(header: true, child: Text('Postęp', style: titleStyle)),
            const SizedBox(height: ZzSpace.md),
            OrderTimeline(currentStatus: o.status, timestamps: timestamps),
          ],
          if (o.isTestOrder) ...[const SizedBox(height: ZzSpace.md), const TestOrderBanner(placed: true)],
          SizedBox(height: o.isTestOrder ? ZzSpace.xl : ZzSpace.md),
          Semantics(header: true, child: Text('Produkty', style: titleStyle)),
          const SizedBox(height: ZzSpace.sm),
          ...o.items.map(
            (it) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text('${it.quantity} × ${it.productName}')),
                  const SizedBox(width: ZzSpace.md),
                  Text(zl(it.lineTotal)),
                ],
              ),
            ),
          ),
          const Divider(height: 24),
          _row('Wartość produktów', zl(o.subtotal)),
          _row('Opłata za dostawę', zl(o.deliveryFee)),
          const SizedBox(height: 4),
          _row(o.isTestOrder ? 'Wartość zamówienia' : 'Razem', zl(o.total), bold: true),
          const SizedBox(height: ZzSpace.xl),
          Semantics(header: true, child: Text('Adres dostawy', style: titleStyle)),
          const SizedBox(height: ZzSpace.sm),
          Text(o.deliveryAddress),
          Text('tel. ${o.contactPhone}', style: TextStyle(color: p.textMuted)),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: bold ? context.zz.text : context.zz.textMuted,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              fontSize: bold ? 17 : 14,
            ),
          ),
        ),
        const SizedBox(width: ZzSpace.md),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: bold ? 17 : 14),
        ),
      ],
    ),
  );
}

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
    var currentIndex = _statusFlow.indexOf(currentStatus);
    if (currentStatus == 'Completed') currentIndex = _statusFlow.length - 1;
    // Zmiana statusu podczas odświeżania: kolory węzłów i łączników przechodzą płynnie (przy „ogranicz ruch" — od razu).
    final duration = ZzMotion.of(context, ZzMotion.slow);
    return Column(
      children: List.generate(_statusFlow.length, (i) {
        final step = _statusFlow[i];
        final done = terminal ? i <= currentIndex : i < currentIndex;
        final current = terminal ? false : i == currentIndex;
        final reached = done || current;
        final isLast = i == _statusFlow.length - 1;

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
                    icon: _statusIcons[step]!,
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
                      child: Text(_statusLabels[step]!),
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
