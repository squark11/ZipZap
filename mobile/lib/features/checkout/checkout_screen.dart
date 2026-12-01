import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/util/format.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/test_order_banner.dart';
import '../../models/cart.dart';
import '../../models/delivery.dart';
import '../../models/purchasing_round.dart';
import '../../models/store_legal.dart';
import '../cart/cart_controller.dart';
import '../home/home_providers.dart';
import '../orders/order_track_screen.dart';

/// Klucz odczytu opcji dostawy: sklep (witryna) + kod pocztowy + opcjonalne położenie klienta.
typedef DeliveryKey = ({String storeId, String postal, double? lat, double? lng});

/// Strefy, terminy i runda pod kod pocztowy — jeden odczyt (plan E3-4 pkt 0, „SIEĆ 2.3"). Dla sieci sklepów
/// lokalizację wybiera serwer; dla sklepu pojedynczego to jego własne strefy.
final deliveryOptionsProvider = FutureProvider.autoDispose.family<DeliveryOptions, DeliveryKey>(
  (ref, k) => ref.read(orderingRepositoryProvider).getDeliveryOptions(k.storeId, k.postal, lat: k.lat, lng: k.lng),
);

final storeLegalProvider = FutureProvider.autoDispose.family<StoreLegal, String>(
  (ref, storeId) => ref.read(orderingRepositoryProvider).getStoreLegal(storeId),
);

/// Wynik odczytu nadaje się do decyzji: załadowany, bez trwającego odświeżenia i bez błędu (w Riverpod 2.6 błąd po
/// nieudanym odświeżeniu zachowuje poprzednią wartość — samo `hasValue` nie wystarcza; plan pkt 2.10).
bool isFresh(AsyncValue<Object?> v) => v.hasValue && !v.isLoading && !v.isRefreshing && !v.hasError;

/// Dokładne argumenty jednej próby złożenia zamówienia — ponawiane bez zmian po niepewnym wyniku (plan pkt 2.11).
typedef CheckoutAttempt = ({
  String cartId,
  String cartToken,
  String zoneId,
  String slotId,
  String address,
  String phone,
  bool consent,
  DateTime? expectedRoundStartsAtUtc,
  String postalCode,
  double? lat,
  double? lng,
});

const _stepTitles = ['Adres', 'Termin', 'Podsumowanie'];

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _street = TextEditingController();
  final _postal = TextEditingController();
  final _city = TextEditingController();
  final _phone = TextEditingController();
  final _postalFocus = FocusNode();
  final _cityFocus = FocusNode();
  final _phoneFocus = FocusNode();

  int _step = 1;
  String? _zoneId;
  String? _slotId;
  String? _day; // wybrany dzień w kroku 2 (yyyy-MM-dd); null = pierwszy z wolnym terminem
  bool _consent = false;
  bool _submitting = false;

  /// Próba o niepewnym wyniku (brak odpowiedzi / 5xx) — blokuje edycję; ponowienie wysyła dokładnie te argumenty.
  CheckoutAttempt? _uncertain;

  /// Komunikat serwera po odrzuceniu (4xx) albo po unieważnieniu wyboru — w pasku akcji, do następnej zmiany.
  String? _serverMessage;
  String? _selectionNotice;

  late final String _idempotencyKey;

  @override
  void initState() {
    super.initState();
    _idempotencyKey = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    // Kod pocztowy z nagłówka Startu („Dowozimy pod…"), jeśli klient go podał.
    final startPostal = ref.read(postalFilterProvider);
    if (startPostal != null) _postal.text = startPostal;
  }

  @override
  void dispose() {
    for (final c in [_street, _postal, _city, _phone]) {
      c.dispose();
    }
    for (final f in [_postalFocus, _cityFocus, _phoneFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _locked => _submitting || _uncertain != null;

  String? get _normalizedPostal => normalizePostal(_postal.text);

  DeliveryKey? _keyFor(Cart c) {
    final postal = _normalizedPostal;
    if (postal == null) return null;
    // Położenie tylko, gdy klient sam je udostępnił na Starcie (sortowanie sklepów wg odległości).
    final loc = ref.watch(myLocationProvider);
    return (storeId: c.storeId, postal: postal, lat: loc?.lat, lng: loc?.lng);
  }

  String get _address => '${_street.text.trim()}, ${_normalizedPostal ?? _postal.text.trim()} ${_city.text.trim()}';

  void _edited() => setState(() => _serverMessage = null);

  void _onPostalChanged(String _) {
    // Inny kod = inne strefy (w sieci: może inna lokalizacja) — wybór strefy i terminu nieaktualny.
    setState(() {
      _serverMessage = null;
      _selectionNotice = null;
      _zoneId = null;
      _slotId = null;
      _day = null;
    });
  }

  /// Po świeżym odczycie: wybór spoza aktualnej listy (albo termin bez miejsc / przed rundą) jest czyszczony.
  void _reconcile(DeliveryOptions o) {
    if (_uncertain != null) return; // dane próby są zamrożone
    String? notice;
    var zoneId = _zoneId;
    var slotId = _slotId;
    if (zoneId != null && !o.zones.any((z) => z.id == zoneId)) {
      zoneId = null;
      slotId = null;
      notice = 'Wybrana strefa nie jest już dostępna — wybierz ją ponownie.';
    } else if (zoneId != null && slotId != null) {
      final slot = o.slotsOf(zoneId).where((s) => s.id == slotId).firstOrNull;
      final round = o.round;
      if (slot == null || slot.remainingCapacity <= 0 || round == null || !round.allowsSlot(slot)) {
        slotId = null;
        notice = 'Wybrany termin nie jest już dostępny — wybierz inny.';
      }
    }
    if (zoneId != _zoneId || slotId != _slotId) {
      setState(() {
        _zoneId = zoneId;
        _slotId = slotId;
        _selectionNotice = notice;
      });
    }
  }

  // ---------------- Warunki kroków (plan pkt 2.4 + 2.10) ----------------

  String? _step1Reason(AsyncValue<DeliveryOptions>? options, {required bool testerBlocked}) {
    if (testerBlocked) return 'Zamówienia w pilotażu są dostępne tylko dla zaproszonych testerów.';
    if (_street.text.trim().isEmpty) return 'Podaj ulicę i numer domu.';
    if (_postal.text.trim().isEmpty) return 'Podaj kod pocztowy.';
    if (_normalizedPostal == null) return 'Kod pocztowy ma format 00-000.';
    if (_city.text.trim().isEmpty) return 'Podaj miejscowość.';
    if (_phone.text.trim().isEmpty) return 'Podaj telefon kontaktowy.';
    if (options == null || options.hasError) {
      return options?.hasError == true
          ? 'Nie udało się sprawdzić dostawy pod ten kod — spróbuj ponownie.'
          : 'Sprawdzamy dostawę pod ten kod…';
    }
    if (!isFresh(options)) return 'Sprawdzamy dostawę pod ten kod…';
    final o = options.requireValue;
    if (!o.served) return 'Ten sklep nie dowozi jeszcze pod ten kod pocztowy.';
    if (o.zones.isEmpty) return 'Sklep nie ma jeszcze stref dostaw.';
    if (_zoneId == null || !o.zones.any((z) => z.id == _zoneId)) return 'Wybierz strefę dostawy.';
    return null;
  }

  String? _step2Reason(DeliveryOptions o) {
    final round = o.round;
    if (round == null) return 'Brak dostępnej rundy zakupowej w najbliższych dniach.';
    if (!round.available) return round.message ?? 'Sklep nie przyjmuje teraz zamówień.';
    if (_slotId == null) return 'Wybierz termin dostawy.';
    final slot = o.slotsOf(_zoneId!).where((s) => s.id == _slotId).firstOrNull;
    if (slot == null || slot.remainingCapacity <= 0) return 'Wybrany termin nie jest już dostępny — wybierz inny.';
    if (!round.allowsSlot(slot)) return 'Wybrany termin jest przed zakupami w rundzie — wybierz późniejszy.';
    return null;
  }

  String? _step3Reason(AsyncValue<StoreLegal> legal) {
    if (legal.hasError) return 'Nie udało się wczytać dokumentów sklepu — spróbuj ponownie.';
    if (!legal.hasValue) return 'Wczytujemy dokumenty sklepu…';
    if (legal.requireValue.requiresAcceptance && !_consent) return 'Zaakceptuj regulamin i politykę prywatności.';
    return null;
  }

  /// Pierwszy brak dla danego kroku (kroki wcześniejsze też muszą być spełnione).
  String? _reasonUpTo(
    int step,
    AsyncValue<DeliveryOptions>? options,
    AsyncValue<StoreLegal> legal, {
    required bool testerBlocked,
  }) {
    final r1 = _step1Reason(options, testerBlocked: testerBlocked);
    if (r1 != null || step == 1) return r1;
    final o = options!.requireValue;
    final r2 = _step2Reason(o);
    if (r2 != null || step == 2) return r2;
    return _step3Reason(legal);
  }

  // ---------------- Wysyłka (plan pkt 2.1, 2.2, 2.7, 2.8, 2.11) ----------------

  Future<void> _submit({
    required Cart cart,
    required DeliveryKey? key,
    required AsyncValue<DeliveryOptions>? options,
    required AsyncValue<StoreLegal> legal,
    required bool testerBlocked,
  }) async {
    if (_submitting) return;
    var attempt = _uncertain;
    if (attempt == null) {
      // Nowa próba: wszystkie warunki na świeżych danych; runda w chwili wysyłki z tego samego odczytu.
      if (key == null || _reasonUpTo(3, options, legal, testerBlocked: testerBlocked) != null) return;
      final o = options!.requireValue;
      attempt = (
        cartId: cart.id,
        cartToken: cart.cartToken,
        zoneId: _zoneId!,
        slotId: _slotId!,
        address: _address,
        phone: _phone.text.trim(),
        consent: _consent,
        expectedRoundStartsAtUtc: o.round?.round?.startsAtUtc,
        postalCode: key.postal,
        lat: key.lat,
        lng: key.lng,
      );
    }
    setState(() {
      _submitting = true;
      _serverMessage = null;
    });
    try {
      final order = await ref
          .read(orderingRepositoryProvider)
          .checkout(
            cartId: attempt.cartId,
            cartToken: attempt.cartToken,
            deliveryZoneId: attempt.zoneId,
            timeSlotId: attempt.slotId,
            deliveryAddress: attempt.address,
            contactPhone: attempt.phone,
            idempotencyKey: _idempotencyKey,
            consentAccepted: attempt.consent,
            expectedRoundStartsAtUtc: attempt.expectedRoundStartsAtUtc,
            postalCode: attempt.postalCode,
            latitude: attempt.lat,
            longitude: attempt.lng,
          );
      ref.read(cartControllerProvider.notifier).clearAfterCheckout();
      // Tryb decyduje zamówienie z serwera (nie lokalna konfiguracja): zamówienie testowe NIGDY nie trafia na płatność.
      if (mounted) {
        if (order.isTestOrder) {
          context.go('/orders/${order.id}', extra: orderJustPlaced);
        } else {
          context.go('/pay/${order.id}');
        }
      }
    } on ApiException catch (e) {
      final status = e.statusCode;
      if (status == null || status >= 500) {
        // Serwer mógł już przyjąć zamówienie — zamrażamy dane próby (ponowienie z tym samym kluczem i argumentami).
        if (mounted) setState(() => _uncertain = attempt);
      } else {
        // 4xx: odrzucone przed utworzeniem zamówienia — edycja odblokowana, komunikat serwera w pasku akcji.
        if (mounted) {
          setState(() {
            _uncertain = null;
            _serverMessage = e.message;
          });
        }
        // 409 (m.in. minął termin graniczny rundy): przyczyny nie zgadujemy ze statusu — odświeżamy rundę i terminy.
        if (status == 409 && key != null) ref.invalidate(deliveryOptionsProvider(key));
      }
    } catch (_) {
      if (mounted) setState(() => _uncertain = attempt);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _serverMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartControllerProvider);
    final c = cart.cart;
    // Pilotaż W1: zamówienia testowe bez opłaty, tylko dla testerów (serwer i tak to egzekwuje).
    final testMode = ref.watch(publicConfigProvider).valueOrNull?.isTestOrdering ?? false;
    final roles = ref.watch(authControllerProvider).user?.roles ?? const <String>[];
    final testerBlocked = testMode && !roles.contains('Tester') && !roles.contains('Admin');
    // Tryb testowy pokazuje etykieta w pasku postępu i podsumowanie — krótki tytuł mieści się przy 360 px.
    final title = testMode ? 'Dostawa' : 'Dostawa i płatność';
    if (c == null || c.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          leading: const ZzBackOrClose(fallback: '/cart'),
          title: Text(title),
        ),
        // Po odświeżeniu strony koszyk jest jeszcze odtwarzany — nie pokazujemy wtedy „pustego koszyka".
        body: cart.restoring && c == null
            ? const LoadingView(label: 'Wczytywanie koszyka…')
            : const EmptyView(icon: Icons.shopping_cart_outlined, title: 'Koszyk jest pusty'),
      );
    }

    // Odczyty obserwowane przez cały ekran, niezależnie od widocznego kroku (providery autoDispose — plan pkt 2.3).
    final key = _keyFor(c);
    final options = key == null ? null : ref.watch(deliveryOptionsProvider(key));
    if (key != null) {
      ref.listen<AsyncValue<DeliveryOptions>>(deliveryOptionsProvider(key), (prev, next) {
        if (isFresh(next)) _reconcile(next.requireValue);
      });
    }
    final legal = ref.watch(storeLegalProvider(c.storeId));

    final reason = _reasonUpTo(_step, options, legal, testerBlocked: testerBlocked);
    final o = options != null && isFresh(options) ? options.requireValue : null;
    final fee = o?.zones.where((z) => z.id == _zoneId).firstOrNull?.deliveryFee ?? 0;

    final Widget content = switch (_step) {
      1 => _stepAddress(context, options, key, testerBlocked: testerBlocked),
      2 => _stepTime(context, options, key),
      _ => _stepSummary(context, c, o, legal, fee, testMode: testMode),
    };

    final readyHint = _step < 3
        ? null
        : (testMode
              ? 'Nie pobieramy żadnej płatności — to zamówienie testowe pilotażu.'
              : 'Płatność potwierdza dostawca — status zaktualizuje się automatycznie.');
    final hint = _serverMessage ?? _selectionNotice ?? reason ?? readyHint;
    final hintIsWarning = _serverMessage != null || _selectionNotice != null || (reason != null && _step == 3);

    final VoidCallback? primary;
    final String primaryLabel;
    if (_step < 3) {
      primaryLabel = 'Dalej';
      primary = reason == null ? () => _goTo(_step + 1) : null;
    } else if (_uncertain != null) {
      primaryLabel = 'Ponów wysyłanie (te same dane)';
      primary = () => _submit(cart: c, key: key, options: options, legal: legal, testerBlocked: testerBlocked);
    } else {
      primaryLabel = testMode ? 'Złóż zamówienie' : 'Zamów i zapłać'; // pełna nazwa trybu w pasku postępu
      primary = reason == null
          ? () => _submit(cart: c, key: key, options: options, legal: legal, testerBlocked: testerBlocked)
          : null;
    }

    return PopScope(
      // Systemowe „wstecz" cofa o krok; w kroku 1 (albo po niepewnej wysyłce) wychodzi z ekranu.
      canPop: _step == 1 || _locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 1 && !_locked) _goTo(_step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const ZzBackOrClose(fallback: '/cart'),
          title: Text(title),
        ),
        body: ZzPage(
          child: Column(
            children: [
              ZzStepProgress(
                step: _step,
                title: _stepTitles[_step - 1],
                badge: testMode && !testerBlocked ? 'Zamówienie testowe' : null,
                badgeSemantics: 'Zamówienie testowe — bez opłaty, nie pobieramy płatności.',
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: ZzMotion.of(context, ZzMotion.slow),
                  switchInCurve: ZzMotion.enter,
                  switchOutCurve: ZzMotion.exit,
                  layoutBuilder: (current, previous) =>
                      Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                  child: KeyedSubtree(
                    key: ValueKey('checkout-step-$_step'),
                    child: SingleChildScrollView(
                      key: const ValueKey('checkout-step-scroll'),
                      padding: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.md, ZzSpace.screen, ZzSpace.md),
                      child: content,
                    ),
                  ),
                ),
              ),
              ZzActionBar(
                primaryLabel: primaryLabel,
                onPrimary: primary,
                busy: _submitting,
                onBack: _step > 1 && !_locked ? () => _goTo(_step - 1) : null,
                hint: hint,
                hintIsWarning: hintIsWarning,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- Krok 1: adres, telefon, strefa ----------------

  Widget _stepAddress(
    BuildContext context,
    AsyncValue<DeliveryOptions>? options,
    DeliveryKey? key, {
    required bool testerBlocked,
  }) {
    if (testerBlocked) return const TestOrderBanner(blocked: true);
    final enabled = !_locked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _street,
          enabled: enabled,
          onChanged: (_) => _edited(),
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _postalFocus.requestFocus(),
          autofillHints: const [AutofillHints.streetAddressLine1],
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Ulica i numer',
            hintText: 'np. Raba Wyżna 12',
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
        ),
        const SizedBox(height: ZzSpace.md),
        // Kod i miejscowość w jednym rzędzie (jak na kopercie) — krok 1 mieści się bez przewijania przy 360 × 600.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 140, // etykieta „Kod pocztowy" (mała, nad polem) mieści się w całości
              child: TextField(
                controller: _postal,
                focusNode: _postalFocus,
                enabled: enabled,
                onChanged: _onPostalChanged,
                keyboardType: TextInputType.datetime, // cyfry + „-" (klawiatura numeryczna z myślnikiem)
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _cityFocus.requestFocus(),
                autofillHints: const [AutofillHints.postalCode],
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: 'Kod pocztowy',
                  hintText: '00-000',
                  counterText: '',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ),
            const SizedBox(width: ZzSpace.md),
            Expanded(
              child: TextField(
                controller: _city,
                focusNode: _cityFocus,
                enabled: enabled,
                onChanged: (_) => _edited(),
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _phoneFocus.requestFocus(),
                autofillHints: const [AutofillHints.addressCity],
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Miejscowość',
                  hintText: 'np. Raba Wyżna',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: ZzSpace.md),
        TextField(
          controller: _phone,
          focusNode: _phoneFocus,
          enabled: enabled,
          onChanged: (_) => _edited(),
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.telephoneNumber],
          decoration: const InputDecoration(
            labelText: 'Telefon kontaktowy',
            hintText: '600 100 200',
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
        ),
        const SizedBox(height: ZzSpace.lg),
        _zones(context, options, key),
      ],
    );
  }

  Widget _zones(BuildContext context, AsyncValue<DeliveryOptions>? options, DeliveryKey? key) {
    if (options == null) return const SizedBox.shrink(); // brak poprawnego kodu — strefy pojawią się po jego podaniu
    if (options.hasError && !options.isLoading) {
      return ZzNotice(
        kind: ZzNoticeKind.danger,
        message: 'Nie udało się sprawdzić dostawy pod ten kod.',
        action: TextButton(
          onPressed: () => ref.invalidate(deliveryOptionsProvider(key!)),
          child: const Text('Spróbuj ponownie'),
        ),
      );
    }
    if (!isFresh(options)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: ZzSpace.md),
        child: Semantics(
          label: 'Sprawdzamy dostawę pod ten kod',
          child: LinearProgressIndicator(color: context.zz.brandStrong),
        ),
      );
    }
    final o = options.requireValue;
    if (!o.served) {
      return const ZzNotice(kind: ZzNoticeKind.warning, message: 'Ten sklep nie dowozi jeszcze pod ten kod pocztowy.');
    }
    if (o.zones.isEmpty) {
      return const ZzNotice(kind: ZzNoticeKind.warning, message: 'Sklep nie ma jeszcze stref dostaw.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 20,
          child: Text(
            'Strefa dostawy',
            style: TextStyle(color: context.zz.heading, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: ZzSpace.sm),
        for (final (i, z) in o.zones.indexed) ...[
          if (i > 0) const SizedBox(height: ZzSpace.xs),
          ZzChoiceCard(
            title: z.name,
            trailing: zl(z.deliveryFee),
            selected: z.id == _zoneId,
            onTap: _locked
                ? null
                : () => setState(() {
                    if (_zoneId != z.id) {
                      _slotId = null; // zmiana strefy czyści termin (plan pkt 2.9)
                      _day = null;
                    }
                    _zoneId = z.id;
                    _serverMessage = null;
                    _selectionNotice = null;
                  }),
          ),
        ],
      ],
    );
  }

  // ---------------- Krok 2: runda + siatka dni i godzin ----------------

  Widget _stepTime(BuildContext context, AsyncValue<DeliveryOptions>? options, DeliveryKey? key) {
    if (options == null) return const SizedBox.shrink();
    if (options.hasError && !options.isLoading) {
      return ZzNotice(
        kind: ZzNoticeKind.danger,
        message: 'Nie udało się wczytać rundy i terminów.',
        action: TextButton(
          onPressed: () => ref.invalidate(deliveryOptionsProvider(key!)),
          child: const Text('Spróbuj ponownie'),
        ),
      );
    }
    if (!isFresh(options)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: ZzSpace.md),
        child: Semantics(
          label: 'Sprawdzamy dostępne terminy',
          child: LinearProgressIndicator(color: context.zz.brandStrong),
        ),
      );
    }
    final o = options.requireValue;
    final round = o.round;
    if (round == null || !round.available || round.round == null) {
      return ZzNotice(
        kind: ZzNoticeKind.warning,
        title: round?.reason == 'store_closed' ? 'Sklep jest zamknięty' : 'Brak dostępnej rundy zakupowej',
        message: round?.message ?? 'Sklep nie przyjmuje teraz zamówień.',
      );
    }
    final slots = _zoneId == null ? const <TimeSlot>[] : o.slotsOf(_zoneId!);
    if (slots.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _roundLine(context, round),
          const SizedBox(height: ZzSpace.md),
          const ZzNotice(kind: ZzNoticeKind.warning, message: 'Brak dostępnych terminów w tej strefie.'),
        ],
      );
    }
    bool usable(TimeSlot s) => s.remainingCapacity > 0 && round.allowsSlot(s);
    final days = <String>[];
    for (final s in slots) {
      if (!days.contains(s.date)) days.add(s.date);
    }
    final shownDays = days.take(8).toList();
    final selectedSlotDay = slots.where((s) => s.id == _slotId).firstOrNull?.date;
    final day = (_day != null && shownDays.contains(_day))
        ? _day!
        : (selectedSlotDay ??
              shownDays.firstWhere((d) => slots.any((s) => s.date == d && usable(s)), orElse: () => shownDays.first));
    final hours = slots.where((s) => s.date == day).take(12).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _roundLine(context, round),
        const SizedBox(height: ZzSpace.md),
        _grid(
          label: 'Dzień dostawy',
          columns: 4,
          children: [
            for (final d in shownDays)
              ZzSlotCard(
                label: friendlyDate(d),
                sublabel: _weekday(d),
                selected: d == day,
                enabled: slots.any((s) => s.date == d && usable(s)),
                semanticLabel: '${friendlyDate(d)}, ${_weekday(d)}',
                onTap: _locked ? null : () => setState(() => _day = d),
              ),
          ],
        ),
        const SizedBox(height: ZzSpace.md),
        _grid(
          label: 'Godzina dostawy',
          columns: 3,
          children: [
            for (final s in hours)
              ZzSlotCard(
                label: s.hours,
                sublabel: s.remainingCapacity <= 0
                    ? 'brak miejsc'
                    : (!round.allowsSlot(s) ? 'za wcześnie' : 'wolne: ${s.remainingCapacity}'),
                selected: s.id == _slotId,
                enabled: usable(s),
                semanticLabel:
                    '${s.label}, ${s.remainingCapacity <= 0 ? 'brak miejsc' : (!round.allowsSlot(s) ? 'za wcześnie — dostawy od ${round.earliestDeliveryLabel ?? 'później'}' : 'wolne miejsca: ${s.remainingCapacity}')}',
                onTap: _locked
                    ? null
                    : () => setState(() {
                        _slotId = s.id;
                        _day = s.date;
                        _serverMessage = null;
                        _selectionNotice = null;
                      }),
              ),
          ],
        ),
      ],
    );
  }

  /// „Zakupy: dziś, 16:00 · zamów do 15:30" (+ czas polski).
  Widget _roundLine(BuildContext context, RoundPreview p) {
    final r = p.round!;
    final text = 'Zakupy: ${_lowerFirst(r.label)} · ${_lowerFirst(cutoffPhrase(r))} · czas polski';
    return Semantics(
      label:
          'Zakupy w sklepie: ${r.label}. ${cutoffPhrase(r)} — później zamówienie trafi do kolejnej rundy. '
          '${p.earliestDeliveryLabel == null ? '' : 'Dostawa najwcześniej: ${p.earliestDeliveryLabel}. '}'
          'Godziny według czasu polskiego.',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: ZzSpace.md, vertical: 6),
        decoration: BoxDecoration(color: context.zz.brandTint, borderRadius: BorderRadius.circular(ZzRadius.field)),
        child: Row(
          children: [
            Icon(Icons.shopping_basket_outlined, size: 18, color: context.zz.brandStrong),
            const SizedBox(width: ZzSpace.sm),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.zz.text, fontWeight: FontWeight.w600, fontSize: 13, height: 1.25),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Siatka o stałej liczbie kolumn i odstępie 4/8 px (bez przewijania — wszystkie opcje widoczne).
  Widget _grid({required String label, required int columns, required List<Widget> children}) {
    final gap = columns == 4 ? ZzSpace.sm : ZzSpace.xs;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final row = children.sublist(i, min(i + columns, children.length));
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
          child: Row(
            children: [
              for (var j = 0; j < columns; j++) ...[
                if (j > 0) SizedBox(width: gap),
                Expanded(child: j < row.length ? row[j] : const SizedBox.shrink()),
              ],
            ],
          ),
        ),
      );
    }
    // Bez widocznego nagłówka (budżet wysokości) — grupa opisana dla czytnika ekranu.
    return Semantics(
      container: true,
      label: label,
      explicitChildNodes: true,
      child: Column(children: rows),
    );
  }

  // ---------------- Krok 3: podsumowanie, dokumenty, zgoda ----------------

  Widget _stepSummary(
    BuildContext context,
    Cart c,
    DeliveryOptions? o,
    AsyncValue<StoreLegal> legal,
    double fee, {
    required bool testMode,
  }) {
    final p = context.zz;
    final zone = o?.zones.where((z) => z.id == _zoneId).firstOrNull;
    final slot = (o != null && _zoneId != null) ? o.slotsOf(_zoneId!).where((s) => s.id == _slotId).firstOrNull : null;
    final count = c.items.length;
    final products = '$count ${_productsWord(count)} · ${zl(c.subtotal)}';
    final address = '$_address · tel. ${_phone.text.trim()}';
    final canEdit = !_locked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_uncertain != null) ...[
          ZzNotice(
            kind: ZzNoticeKind.warning,
            title: 'Nie wiemy, czy zamówienie dotarło',
            message:
                'Połączenie przerwało się podczas wysyłania. Sprawdź Zamówienia albo ponów wysyłanie — wyślemy te same '
                'dane, więc zamówienie się nie powtórzy.',
            action: OutlinedButton(onPressed: () => context.go('/orders'), child: const Text('Sprawdź w Zamówieniach')),
          ),
          const SizedBox(height: ZzSpace.md),
        ],
        ZzEditableRow(
          icon: Icons.shopping_bag_outlined,
          value: products,
          semanticLabel: 'Produkty: $products',
          actionLabel: 'Pokaż',
          onAction: () => _showItems(context, c),
        ),
        ZzEditableRow(
          icon: Icons.home_outlined,
          value: address,
          semanticLabel: 'Adres dostawy: $address',
          onAction: canEdit ? () => _goTo(1) : null,
        ),
        if (slot != null)
          ZzEditableRow(
            icon: Icons.schedule,
            value: '${slot.label} · ${zone?.name ?? 'dostawa'}',
            semanticLabel: 'Termin dostawy: ${slot.label}, strefa ${zone?.name ?? 'dostawa'}',
            onAction: canEdit ? () => _goTo(2) : null,
          )
        else
          ZzEditableRow(
            icon: Icons.schedule,
            value: 'Wybierz termin ponownie',
            semanticLabel: 'Termin dostawy nie jest wybrany',
            actionLabel: 'Wybierz',
            warn: true,
            onAction: canEdit ? () => _goTo(2) : null,
          ),
        Divider(height: ZzSpace.xl, color: p.border),
        ZzSummaryRow(label: 'Opłata za dostawę', value: zl(fee)),
        if (testMode) ...[
          ZzSummaryRow(label: 'Wartość zamówienia', value: zl(c.subtotal + fee)),
          const ZzSummaryRow(label: 'Opłata', value: 'bez opłaty — zamówienie testowe', strong: true, wideValue: true),
          const SizedBox(height: ZzSpace.xs),
          Text(
            'Pilotaż dla zaproszonych testerów: nie pobieramy płatności. Towar kupi i dowiezie Dowózka.pl.',
            style: TextStyle(color: p.textMuted, fontSize: 12, height: 1.3),
          ),
        ] else
          ZzSummaryRow(label: 'Razem', value: zl(c.subtotal + fee), strong: true),
        const SizedBox(height: ZzSpace.sm),
        _legal(context, legal, c.storeId, enabled: canEdit),
      ],
    );
  }

  Widget _legal(BuildContext context, AsyncValue<StoreLegal> legal, String storeId, {required bool enabled}) {
    final p = context.zz;
    if (legal.hasError && !legal.isLoading) {
      return ZzNotice(
        kind: ZzNoticeKind.danger,
        message: 'Nie udało się wczytać dokumentów sklepu.',
        action: TextButton(
          onPressed: () => ref.invalidate(storeLegalProvider(storeId)),
          child: const Text('Spróbuj ponownie'),
        ),
      );
    }
    final l = legal.valueOrNull;
    if (l == null) return const SizedBox.shrink();
    final docs = <(String, String)>[
      if ((l.termsUrl ?? '').isNotEmpty) ('regulamin', l.termsUrl!),
      if ((l.privacyUrl ?? '').isNotEmpty) ('politykę prywatności', l.privacyUrl!),
      if ((l.gdprUrl ?? '').isNotEmpty) ('informację RODO', l.gdprUrl!),
    ];
    if (!l.requiresAcceptance && docs.isEmpty) return const SizedBox.shrink();
    final linkStyle = TextStyle(
      color: p.brandStrong,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );
    final spans = <InlineSpan>[];
    for (final (i, d) in docs.indexed) {
      if (i > 0) spans.add(TextSpan(text: i == docs.length - 1 ? ' i ' : ', '));
      spans.add(TextSpan(text: d.$1, style: linkStyle, recognizer: TapGestureRecognizer()..onTap = () => _open(d.$2)));
    }
    final text = Text.rich(
      TextSpan(
        style: TextStyle(color: p.text, fontSize: 13, height: 1.35),
        children: l.requiresAcceptance
            ? [
                const TextSpan(text: 'Akceptuję '),
                if (docs.isEmpty) const TextSpan(text: 'regulamin i politykę prywatności') else ...spans,
                const TextSpan(text: ' sklepu.'),
              ]
            : [const TextSpan(text: 'Dokumenty sklepu: '), ...spans, const TextSpan(text: '.')],
      ),
    );
    if (!l.requiresAcceptance) return text;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: zzMinTouch,
          height: zzMinTouch,
          child: Checkbox(
            value: _consent,
            activeColor: p.brandStrong,
            semanticLabel: 'Akceptuję regulamin i politykę prywatności sklepu',
            onChanged: enabled
                ? (v) => setState(() {
                    _consent = v ?? false;
                    _serverMessage = null;
                  })
                : null,
          ),
        ),
        const SizedBox(width: ZzSpace.xs),
        Expanded(child: text),
      ],
    );
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    var ok = false;
    if (uri != null) ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      showZzMessage(context, 'Nie udało się otworzyć dokumentu.', kind: ZzMessageKind.error);
    }
  }

  /// Pełna lista produktów — tylko do podglądu (nic do wyboru).
  void _showItems(BuildContext context, Cart c) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(ZzSpace.screen, 0, ZzSpace.screen, ZzSpace.lg),
          children: [
            for (final it in c.items)
              ZzSummaryRow(label: '${it.quantity} × ${it.productName}', value: zl(it.lineTotal)),
            const SizedBox(height: ZzSpace.sm),
            ZzSummaryRow(label: 'Wartość produktów', value: zl(c.subtotal), strong: true),
          ],
        ),
      ),
    );
  }
}

const _weekdays = ['pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'];
String _weekday(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : _weekdays[d.weekday - 1];
}

String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

/// 1 produkt, 2–4 produkty, 5+ produktów (12–14 produktów).
String _productsWord(int n) {
  if (n == 1) return 'produkt';
  final d = n % 10, t = n % 100;
  return (d >= 2 && d <= 4 && (t < 12 || t > 14)) ? 'produkty' : 'produktów';
}
