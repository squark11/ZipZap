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
import '../../models/order.dart';
import 'order_status_copy.dart';

/// Znacznik `extra` przejścia na śledzenie prosto po złożeniu zamówienia (tylko w pamięci, nie w adresie).
const orderJustPlaced = 'order-just-placed';

class OrderTrackScreen extends ConsumerStatefulWidget {
  final String orderId;

  /// Odstęp odświeżania statusu (testy skracają).
  final Duration pollEvery;

  /// Prosto po złożeniu zamówienia: znak sukcesu i „Zamówienie przyjęte" nad kartą statusu (E3-9).
  final bool justPlaced;
  const OrderTrackScreen({
    super.key,
    required this.orderId,
    this.pollEvery = const Duration(seconds: 5),
    this.justPlaced = false,
  });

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
          if (widget.justPlaced && !cancelled) ...[
            const SizedBox(height: ZzSpace.sm),
            const Center(child: ZzSuccessMark(size: 72, semanticsLabel: 'Zamówienie złożone')),
            const SizedBox(height: ZzSpace.sm),
            Semantics(
              header: true,
              child: Text(
                // Karta poniżej mówi już „Zamówienie przyjęte" — tu podziękowanie, bez powtórzenia.
                'Dziękujemy za zamówienie',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(color: p.heading, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: ZzSpace.lg),
          ],
          ZzDeliveryCard(
            statusKey: o.status,
            headline: copy.headline,
            detail: copy.detail,
            tone: copy.tone,
            windowLabel: cancelled ? null : o.deliveryWindowLabel,
            roundLabel: o.isActive ? o.purchasingRound?.label : null,
            icon: o.isActive ? orderStepIcons[o.status] : null,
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
