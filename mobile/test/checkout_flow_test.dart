// Redesign, Etap 3 (E3-4) — checkout w 3 krokach (plan docs/redesign/plany/e3-4-checkout.md): kształt żądania
// (z kodem pocztowym — sieć sklepów), bramki kroków, aktualność wyboru, wysyłka bez duplikatów, niepewny wynik,
// 409, tryb testowy, układ bez przewijania przy 360 × 600, klawiatura, tekst 130 %, „wstecz".
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/auth/auth_controller.dart';
import 'package:zipzap/core/auth/auth_state.dart';
import 'package:zipzap/core/config/public_config.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/features/cart/cart_controller.dart';
import 'package:zipzap/features/cart/ordering_repository.dart';
import 'package:zipzap/features/checkout/checkout_screen.dart';
import 'package:zipzap/features/home/home_providers.dart';
import 'package:zipzap/models/cart.dart';
import 'package:zipzap/models/delivery.dart';
import 'package:zipzap/models/order.dart';
import 'package:zipzap/models/store_legal.dart';
import 'package:zipzap/models/user.dart';

import 'support/app_fonts.dart';

const _sid = '22222222-2222-2222-2222-222222222222';

String _iso(int addDays) {
  final n = DateTime.now().add(Duration(days: addDays));
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

final _roundStart = DateTime.utc(2030, 1, 1, 11);

Map<String, dynamic> _round({bool available = true}) => {
  'available': available,
  'message': available ? null : 'Brak dostępnej rundy zakupowej w najbliższych dniach.',
  'round': available
      ? {
          'localDate': _iso(0),
          'localTime': '12:00:00',
          'cutoffLocalDate': _iso(0),
          'cutoffLocalTime': '11:30:00',
          'timeZone': 'Europe/Warsaw',
          'startsAtUtc': _roundStart.toIso8601String(),
          'cutoffAtUtc': _roundStart.subtract(const Duration(minutes: 30)).toIso8601String(),
        }
      : null,
  'earliestDelivery': available ? {'localDate': _iso(0), 'localTime': '00:00:00'} : null,
};

String _hh(int h) => '${h.toString().padLeft(2, '0')}:00:00';

/// Opcje dostawy: `zones` stref („Dostawa", „Strefa 2"…), każda z `days` × `hours` terminami (od 8:00 co godzinę).
DeliveryOptions _opts({
  int zones = 1,
  int days = 2,
  int hours = 2,
  bool served = true,
  bool round = true,
  int capacity = 5,
  Set<String> dropSlots = const {},
}) => DeliveryOptions.fromJson({
  'served': served,
  'reason': served ? null : 'not_served',
  'zones': served
      ? [
          for (var z = 0; z < zones; z++)
            {'id': 'z$z', 'name': z == 0 ? 'Dostawa' : 'Strefa ${z + 1}', 'deliveryFee': 9.9},
        ]
      : [],
  'slots': served
      ? [
          for (var z = 0; z < zones; z++)
            for (var d = 0; d < days; d++)
              for (var h = 0; h < hours; h++)
                if (!dropSlots.contains('s$z-$d-$h'))
                  {
                    'id': 's$z-$d-$h',
                    'deliveryZoneId': 'z$z',
                    'date': _iso(d + 1),
                    'startTime': _hh(8 + h),
                    'endTime': _hh(9 + h),
                    'maxOrders': 10,
                    'reservedCount': 10 - capacity,
                    'remainingCapacity': capacity,
                  },
        ]
      : [],
  'round': served ? _round(available: round) : null,
});

Cart _cart() => Cart.fromJson({
  'id': 'c1',
  'storeId': _sid,
  'cartToken': 'tok',
  'status': 'Active',
  'subtotal': 26.37,
  'items': [
    {
      'productId': 'p1',
      'productName': 'Mleko 2% 1 l',
      'unitPrice': 3.49,
      'unit': 'szt',
      'quantity': 3,
      'lineTotal': 10.47,
    },
    {
      'productId': 'p2',
      'productName': 'Chleb wiejski',
      'unitPrice': 6.49,
      'unit': 'szt',
      'quantity': 1,
      'lineTotal': 6.49,
    },
    {'productId': 'p3', 'productName': 'Masło', 'unitPrice': 9.41, 'unit': 'szt', 'quantity': 1, 'lineTotal': 9.41},
  ],
});

Map<String, dynamic> _orderJson(String mode) => {
  'id': 'o1',
  'storeId': _sid,
  'status': 'Placed',
  'subtotal': 26.37,
  'commissionAmount': 2.6,
  'deliveryFee': 9.9,
  'total': 36.27,
  'currency': 'PLN',
  'deliveryZoneId': 'z0',
  'timeSlotId': 's0-0-0',
  'deliveryAddress': 'x',
  'contactPhone': 'x',
  'placedAtUtc': '2030-01-01T10:00:00Z',
  'items': [],
  'history': [],
  'paymentMode': mode,
};

class _Repo extends OrderingRepository {
  _Repo() : super(_Offline());
  DeliveryOptions Function(String postal, int call) options = (_, _) => _opts();
  Completer<DeliveryOptions>? hold;
  int optionsCalls = 0;
  final postals = <String>[];
  Future<StoreLegal> Function() legal = () async => const StoreLegal();
  final calls = <Map<String, Object?>>[];
  Future<Order> Function(int n) onCheckout = (_) async => Order.fromJson(_orderJson('online'));

  @override
  Future<DeliveryOptions> getDeliveryOptions(String storeId, String postalCode, {double? lat, double? lng}) async {
    optionsCalls++;
    postals.add(postalCode);
    final h = hold;
    if (h != null) return h.future;
    return options(postalCode, optionsCalls);
  }

  @override
  Future<StoreLegal> getStoreLegal(String storeId) => legal();

  @override
  Future<Order> checkout({
    required String cartId,
    required String cartToken,
    required String deliveryZoneId,
    required String timeSlotId,
    required String deliveryAddress,
    required String contactPhone,
    required String idempotencyKey,
    bool consentAccepted = false,
    DateTime? expectedRoundStartsAtUtc,
    String? postalCode,
    double? latitude,
    double? longitude,
  }) {
    calls.add({
      'cartId': cartId,
      'token': cartToken,
      'zone': deliveryZoneId,
      'slot': timeSlotId,
      'address': deliveryAddress,
      'phone': contactPhone,
      'key': idempotencyKey,
      'consent': consentAccepted,
      'round': expectedRoundStartsAtUtc,
      'postal': postalCode,
      'lat': latitude,
      'lng': longitude,
    });
    return onCheckout(calls.length);
  }
}

class _Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      throw ApiException(code: 'network', message: 'offline');
}

class _FakeCart extends CartController {
  bool cleared = false;
  @override
  CartState build() => CartState(cart: _cart());
  @override
  void clearAfterCheckout() {
    cleared = true;
    state = const CartState();
  }
}

class _User extends AuthController {
  _User(this.roles);
  final List<String> roles;
  @override
  AuthState build() =>
      AuthState(AuthStatus.authenticated, AppUser(id: 'u1', email: 'tester@example.test', fullName: 'T', roles: roles));
}

Future<(_Repo, _FakeCart)> _pump(
  WidgetTester tester, {
  _Repo? repo,
  Size size = const Size(360, 600),
  double textScale = 1,
  bool reduce = true,
  bool testMode = false,
  List<String> roles = const ['Customer'],
  String? startPostal,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final r = repo ?? _Repo();
  final cart = _FakeCart();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(_Offline()),
        orderingRepositoryProvider.overrideWithValue(r),
        cartControllerProvider.overrideWith(() => cart),
        authControllerProvider.overrideWith(() => _User(roles)),
        publicConfigProvider.overrideWith((_) async => PublicConfig(paymentMode: testMode ? 'test' : 'online')),
        if (startPostal != null) postalFilterProvider.overrideWith((_) => startPostal),
      ],
      child: MaterialApp.router(
        theme: ZzTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: reduce),
          child: child!,
        ),
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('KOSZYK')),
            ),
            GoRoute(path: '/checkout', builder: (_, _) => const CheckoutScreen()),
            GoRoute(
              path: '/orders',
              builder: (_, _) => const Scaffold(body: Text('ZAMÓWIENIA')),
            ),
            GoRoute(
              path: '/orders/:id',
              builder: (_, s) => Scaffold(body: Text('ŚLEDZENIE ${s.pathParameters['id']}')),
            ),
            GoRoute(
              path: '/pay/:id',
              builder: (_, s) => Scaffold(body: Text('PŁATNOŚĆ ${s.pathParameters['id']}')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.text('KOSZYK'))).push('/checkout');
  await tester.pumpAndSettle();
  return (r, cart);
}

Finder _field(String label) => find.widgetWithText(TextField, label);
Finder _btn(String label) =>
    find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(_btn(label).first).onPressed != null;

Future<void> _fillStep1(
  WidgetTester tester, {
  String street = '  Raba Wyżna 12 ',
  String postal = '34721',
  String city = 'Raba Wyżna',
  String phone = ' 600 100 200 ',
  String zone = 'Dostawa',
}) async {
  await tester.enterText(_field('Ulica i numer'), street);
  await tester.enterText(_field('Kod pocztowy'), postal);
  await tester.enterText(_field('Miejscowość'), city);
  await tester.enterText(_field('Telefon kontaktowy'), phone);
  await tester.pumpAndSettle();
  final card = find.descendant(of: find.byType(ZzChoiceCard), matching: find.text(zone));
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
}

Future<void> _toSummary(WidgetTester tester, {String hour = '08:00–09:00'}) async {
  await _fillStep1(tester);
  await tester.tap(_btn('Dalej'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(hour));
  await tester.pumpAndSettle();
  await tester.tap(_btn('Dalej'));
  await tester.pumpAndSettle();
}

double _maxScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: find.byKey(const ValueKey('checkout-step-scroll')), matching: find.byType(Scrollable)).first,
    )
    .position
    .maxScrollExtent;

/// Przycisk w całości w oknie i nad ewentualną klawiaturą.
void _expectActionVisible(WidgetTester tester, String label, {double keyboard = 0}) {
  final r = tester.getRect(_btn(label).first);
  expect(r.top, greaterThanOrEqualTo(0));
  expect(
    r.bottom,
    lessThanOrEqualTo(tester.view.physicalSize.height - keyboard + 0.01),
    reason: '$label nad dolną krawędzią',
  );
}

void main() {
  setUpAll(loadAppFonts);
  testWidgets('żądanie: adres złożony z pól (ten sam kod co w polu), trim, id strefy i terminu, runda, kod pocztowy', (
    tester,
  ) async {
    final (repo, cart) = await _pump(tester);
    await _toSummary(tester, hour: '09:00–10:00');
    expect(find.text('Krok 3 z 3 · Podsumowanie'), findsOneWidget);
    await tester.tap(_btn('Zamów i zapłać'));
    await tester.pumpAndSettle();

    expect(repo.calls, hasLength(1));
    final c = repo.calls.single;
    expect(c['cartId'], 'c1');
    expect(c['token'], 'tok');
    expect(c['zone'], 'z0');
    expect(c['slot'], 's0-0-1');
    expect(c['address'], 'Raba Wyżna 12, 34-721 Raba Wyżna');
    expect(c['phone'], '600 100 200');
    expect(c['postal'], '34-721');
    expect(c['consent'], isFalse);
    expect(c['round'], _roundStart, reason: 'expectedRoundStartsAtUtc = round.startsAtUtc z tego samego odczytu');
    expect(c['lat'], isNull, reason: 'bez udostępnionej lokalizacji');
    expect(repo.postals.toSet(), {'34-721'});
    expect(cart.cleared, isTrue);
    expect(find.text('PŁATNOŚĆ o1'), findsOneWidget, reason: 'zwykłe zamówienie → płatność');
  });

  testWidgets('kod z nagłówka Startu wstępnie w polu; zmiana kodu → nowy odczyt i wyczyszczona strefa', (tester) async {
    final (repo, _) = await _pump(tester, startPostal: '34-721');
    expect(tester.widget<TextField>(_field('Kod pocztowy')).controller!.text, '34-721');
    await _fillStep1(tester);
    expect(_enabled(tester, 'Dalej'), isTrue);
    await tester.enterText(_field('Kod pocztowy'), '34-700');
    await tester.pumpAndSettle();
    expect(repo.postals.last, '34-700');
    expect(_enabled(tester, 'Dalej'), isFalse, reason: 'strefa wyczyszczona po zmianie kodu');
    expect(find.text('Wybierz strefę dostawy.'), findsOneWidget);
  });

  testWidgets('bramki kroku 1 w kolejności, nieprawidłowy kod, „nie dowozimy", 0 stref → brak przejścia i wysyłki', (
    tester,
  ) async {
    final repo = _Repo();
    await _pump(tester, repo: repo);
    expect(find.text('Podaj ulicę i numer domu.'), findsOneWidget);
    expect(_enabled(tester, 'Dalej'), isFalse);
    await tester.enterText(_field('Ulica i numer'), 'Rynek 1');
    await tester.pump();
    expect(find.text('Podaj kod pocztowy.'), findsOneWidget);
    await tester.enterText(_field('Kod pocztowy'), '3472');
    await tester.pump();
    expect(find.text('Kod pocztowy ma format 00-000.'), findsOneWidget);
    expect(repo.optionsCalls, 0, reason: 'bez pełnego kodu nie pytamy serwera');

    repo.options = (_, _) => _opts(served: false);
    await tester.enterText(_field('Kod pocztowy'), '99-999');
    await tester.enterText(_field('Miejscowość'), 'X');
    await tester.enterText(_field('Telefon kontaktowy'), '600');
    await tester.pumpAndSettle();
    expect(find.text('Ten sklep nie dowozi jeszcze pod ten kod pocztowy.'), findsWidgets);
    expect(_enabled(tester, 'Dalej'), isFalse);

    repo.options = (_, _) => _opts(zones: 0);
    await tester.enterText(_field('Kod pocztowy'), '34-721');
    await tester.pumpAndSettle();
    expect(find.text('Sklep nie ma jeszcze stref dostaw.'), findsWidgets);
    expect(_enabled(tester, 'Dalej'), isFalse);
    expect(repo.calls, isEmpty);
  });

  testWidgets('strefa wybierana dotknięciem (bez automatycznego wyboru); 4 strefy → id dotkniętej, przycisk widoczny', (
    tester,
  ) async {
    final repo = _Repo()..options = (_, _) => _opts(zones: 4);
    await _pump(tester, repo: repo);
    await _fillStep1(tester, zone: 'Strefa 4');
    // Plan pkt 0: z 4 polami adresu gwarancja „bez przewijania" do 2 stref (sieć: 1 strefa pod kod). Przy 4 strefach
    // lista może się przewinąć — przycisk akcji i tak zawsze widoczny.
    _expectActionVisible(tester, 'Dalej');
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00–09:00'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Zamów i zapłać'));
    await tester.pumpAndSettle();
    expect(repo.calls.single['zone'], 'z3');
    expect(repo.calls.single['slot'], 's3-0-0');
  });

  testWidgets('krok 1 z 2 strefami (zwykły i testowy) — bez przewijania przy 360 × 600', (tester) async {
    for (final test in [false, true]) {
      final repo = _Repo()..options = (_, _) => _opts(zones: 2);
      await _pump(tester, repo: repo, testMode: test, roles: const ['Tester']);
      await _fillStep1(tester, zone: 'Strefa 2');
      expect(_maxScroll(tester), 0, reason: 'testMode=$test');
      _expectActionVisible(tester, 'Dalej');
    }
  });

  testWidgets('jedna strefa nie jest zaznaczana sama', (tester) async {
    await _pump(tester);
    await tester.enterText(_field('Ulica i numer'), 'Rynek 1');
    await tester.enterText(_field('Kod pocztowy'), '34-721');
    await tester.enterText(_field('Miejscowość'), 'Raba Wyżna');
    await tester.enterText(_field('Telefon kontaktowy'), '600');
    await tester.pumpAndSettle();
    expect(find.text('Wybierz strefę dostawy.'), findsOneWidget);
    expect(_enabled(tester, 'Dalej'), isFalse);
  });

  testWidgets('krok 2: 8 dni × 12 godzin — ostatni dzień i ostatnia godzina bez przewijania', (tester) async {
    final repo = _Repo()..options = (_, _) => _opts(days: 8, hours: 12);
    await _pump(tester, repo: repo);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(_maxScroll(tester), 0);
    // Ostatni dzień: chip z datą za 8 dni (dd.MM).
    final last = DateTime.now().add(const Duration(days: 8));
    await tester.tap(find.text('${last.day.toString().padLeft(2, '0')}.${last.month.toString().padLeft(2, '0')}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('19:00–20:00'));
    await tester.pumpAndSettle();
    expect(_maxScroll(tester), 0);
    _expectActionVisible(tester, 'Dalej');
    expect(_enabled(tester, 'Dalej'), isTrue);
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Zamów i zapłać'));
    await tester.pumpAndSettle();
    expect(repo.calls.single['slot'], 's0-7-11');
  });

  testWidgets('krok 2: brak rundy blokuje; termin bez miejsc nie do wybrania', (tester) async {
    final repo = _Repo()..options = (_, _) => _opts(round: false);
    await _pump(tester, repo: repo);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(find.text('Brak dostępnej rundy zakupowej'), findsOneWidget);
    expect(_enabled(tester, 'Dalej'), isFalse);

    final repo2 = _Repo()..options = (_, _) => _opts(capacity: 0);
    await _pump(tester, repo: repo2);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00–09:00'));
    await tester.pumpAndSettle();
    expect(_enabled(tester, 'Dalej'), isFalse, reason: 'brak miejsc');
    expect(find.text('brak miejsc'), findsWidgets);
  });

  testWidgets('krok 3 przy 360 × 600: wymagana zgoda + 3 dokumenty, długi adres, tryb testowy — bez przewijania', (
    tester,
  ) async {
    final repo = _Repo()
      ..legal = () async => const StoreLegal(
        termsUrl: 'https://example.test/r',
        privacyUrl: 'https://example.test/p',
        gdprUrl: 'https://example.test/g',
        requiresAcceptance: true,
      );
    await _pump(tester, repo: repo, testMode: true, roles: const ['Tester']);
    expect(find.text('Zamówienie testowe'), findsOneWidget, reason: 'etykieta w pasku postępu');
    await _fillStep1(
      tester,
      street: 'Bardzo długa ulica imienia kogoś bardzo zasłużonego 123/45',
      city: 'Rabka-Zdrój Górna Kolonia Daleka',
    );
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00–09:00'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(_maxScroll(tester), 0);
    _expectActionVisible(tester, 'Złóż zamówienie');
    expect(find.text('bez opłaty — zamówienie testowe'), findsOneWidget);
    expect(find.text('Opłata za dostawę'), findsOneWidget);
    expect(_enabled(tester, 'Złóż zamówienie'), isFalse, reason: 'zgoda wymagana');
    expect(find.text('Zaakceptuj regulamin i politykę prywatności.'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(_enabled(tester, 'Złóż zamówienie'), isTrue);
    repo.onCheckout = (_) async => Order.fromJson(_orderJson('test'));
    await tester.tap(_btn('Złóż zamówienie'));
    await tester.pumpAndSettle();
    expect(repo.calls.single['consent'], isTrue);
    expect(find.text('ŚLEDZENIE o1'), findsOneWidget, reason: 'zamówienie testowe → śledzenie, nie płatność');
  });

  testWidgets('tester zablokowany: baner zamiast formularza, „Dalej" nieaktywne', (tester) async {
    await _pump(tester, testMode: true, roles: const ['Customer']);
    expect(find.text('Pilotaż dla zaproszonych testerów'), findsOneWidget);
    expect(_field('Ulica i numer'), findsNothing);
    expect(_enabled(tester, 'Dalej'), isFalse);
  });

  testWidgets('podwójne szybkie dotknięcie „Zamów" → jedno wywołanie checkout', (tester) async {
    final repo = _Repo();
    final gate = Completer<Order>();
    repo.onCheckout = (_) => gate.future;
    await _pump(tester, repo: repo);
    await _toSummary(tester);
    await tester.tap(_btn('Zamów i zapłać'));
    await tester.tap(_btn('Zamów i zapłać'), warnIfMissed: false);
    await tester.pump();
    expect(repo.calls, hasLength(1));
    gate.complete(Order.fromJson(_orderJson('online')));
    await tester.pumpAndSettle();
  });

  for (final (name, error) in [
    ('brak sieci', ApiException(code: 'network', message: 'Brak połączenia')),
    ('500', ApiException(code: 'error', message: 'Błąd serwera', statusCode: 500)),
  ]) {
    testWidgets('niepewny wynik ($name): edycja zablokowana, ponowienie z identycznymi danymi i kluczem', (
      tester,
    ) async {
      final repo = _Repo();
      repo.onCheckout = (n) async => n == 1 ? throw error : Order.fromJson(_orderJson('online'));
      await _pump(tester, repo: repo);
      await _toSummary(tester);
      await tester.tap(_btn('Zamów i zapłać'));
      await tester.pumpAndSettle();
      expect(find.text('Nie wiemy, czy zamówienie dotarło'), findsOneWidget);
      expect(find.text('Sprawdź w Zamówieniach'), findsOneWidget);
      expect(find.text('Zmień'), findsNothing, reason: 'wybory i pola zablokowane');
      expect(find.text('Wstecz'), findsNothing);
      await tester.tap(_btn('Ponów wysyłanie (te same dane)'));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(2));
      expect(repo.calls[1], repo.calls[0], reason: 'te same argumenty i ten sam klucz idempotencji');
      expect(find.text('PŁATNOŚĆ o1'), findsOneWidget);
    });
  }

  testWidgets(
    '400: edycja odblokowana, komunikat serwera, ponowienie po zmianie wysyła nowe dane z tym samym kluczem',
    (tester) async {
      final repo = _Repo();
      repo.onCheckout = (n) async => n == 1
          ? throw ApiException(
              code: 'validation',
              message: 'Kod pocztowy nie zgadza się z adresem dostawy.',
              statusCode: 400,
            )
          : Order.fromJson(_orderJson('online'));
      await _pump(tester, repo: repo);
      await _toSummary(tester);
      await tester.tap(_btn('Zamów i zapłać'));
      await tester.pumpAndSettle();
      expect(find.text('Kod pocztowy nie zgadza się z adresem dostawy.'), findsOneWidget);
      expect(find.text('Zmień'), findsWidgets);
      await tester.tap(find.text('Zmień').first);
      await tester.pumpAndSettle();
      await tester.enterText(_field('Telefon kontaktowy'), '700 200 300');
      await tester.pumpAndSettle();
      await tester.tap(_btn('Dalej'));
      await tester.pumpAndSettle();
      await tester.tap(_btn('Dalej'));
      await tester.pumpAndSettle();
      await tester.tap(_btn('Zamów i zapłać'));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(2));
      expect(repo.calls[1]['phone'], '700 200 300');
      expect(repo.calls[1]['key'], repo.calls[0]['key']);
    },
  );

  testWidgets('409: zostaje krok 3, komunikat serwera, odświeżenie; termin zniknął → „Wybierz termin ponownie"', (
    tester,
  ) async {
    final repo = _Repo();
    repo.options = (_, call) => call == 1 ? _opts() : _opts(dropSlots: {'s0-0-0'});
    repo.onCheckout = (_) async =>
        throw ApiException(code: 'conflict', message: 'Minął termin graniczny wybranej rundy.', statusCode: 409);
    await _pump(tester, repo: repo);
    await _toSummary(tester);
    await tester.tap(_btn('Zamów i zapłać'));
    await tester.pumpAndSettle();
    expect(repo.optionsCalls, 2, reason: 'runda i terminy odświeżone');
    expect(find.text('Krok 3 z 3 · Podsumowanie'), findsOneWidget);
    expect(find.text('Minął termin graniczny wybranej rundy.'), findsOneWidget);
    expect(find.text('Wybierz termin ponownie'), findsOneWidget);
    expect(_enabled(tester, 'Zamów i zapłać'), isFalse);
    await tester.tap(find.text('Wybierz'));
    await tester.pumpAndSettle();
    expect(find.text('Krok 2 z 3 · Termin'), findsOneWidget);
  });

  testWidgets(
    'aktualność: w trakcie odświeżania (stary wynik) „Dalej" i „Zamów" zablokowane; po błędzie — ponowienie',
    (tester) async {
      final repo = _Repo();
      await _pump(tester, repo: repo);
      await _toSummary(tester);
      final container = ProviderScope.containerOf(tester.element(find.byType(CheckoutScreen)));
      const DeliveryKey key = (storeId: _sid, postal: '34-721', lat: null, lng: null);
      repo.hold = Completer<DeliveryOptions>();
      container.invalidate(deliveryOptionsProvider(key));
      await tester.pump();
      await tester.pump();
      expect(repo.optionsCalls, 2, reason: 'odświeżenie trwa');
      expect(_enabled(tester, 'Zamów i zapłać'), isFalse);
      await tester.tap(_btn('Zamów i zapłać'), warnIfMissed: false);
      await tester.pump();
      expect(repo.calls, isEmpty);
      repo.hold!.completeError(ApiException(code: 'network', message: 'offline'));
      repo.hold = null;
      await tester.pumpAndSettle();
      expect(_enabled(tester, 'Zamów i zapłać'), isFalse, reason: 'błąd odświeżenia przy zachowanej wartości');
      expect(repo.calls, isEmpty);
      container.invalidate(deliveryOptionsProvider(key));
      await tester.pumpAndSettle();
      expect(_enabled(tester, 'Zamów i zapłać'), isTrue);
    },
  );

  testWidgets('dokumenty: ładowanie i błąd blokują złożenie; ponowienie odblokowuje', (tester) async {
    final repo = _Repo();
    var fail = true;
    repo.legal = () async => fail ? throw ApiException(code: 'network', message: 'offline') : const StoreLegal();
    await _pump(tester, repo: repo);
    await _toSummary(tester);
    expect(find.text('Nie udało się wczytać dokumentów sklepu.'), findsOneWidget);
    expect(_enabled(tester, 'Zamów i zapłać'), isFalse);
    fail = false;
    await tester.tap(find.text('Spróbuj ponownie'));
    await tester.pumpAndSettle();
    expect(_enabled(tester, 'Zamów i zapłać'), isTrue);
  });

  testWidgets('wstecz (przycisk i systemowe) cofa o krok i zachowuje pola, strefę, termin i zgodę', (tester) async {
    final repo = _Repo()
      ..legal = () async => const StoreLegal(termsUrl: 'https://example.test/r', requiresAcceptance: true);
    await _pump(tester, repo: repo);
    await _toSummary(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Wstecz'));
    await tester.pumpAndSettle();
    expect(find.text('Krok 2 z 3 · Termin'), findsOneWidget);
    expect(_enabled(tester, 'Dalej'), isTrue, reason: 'termin zachowany');
    await tester.binding.handlePopRoute(); // systemowe „wstecz"
    await tester.pumpAndSettle();
    expect(find.text('Krok 1 z 3 · Adres'), findsOneWidget);
    expect(tester.widget<TextField>(_field('Telefon kontaktowy')).controller!.text, ' 600 100 200 ');
    expect(_enabled(tester, 'Dalej'), isTrue, reason: 'strefa zachowana');
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue, reason: 'zgoda zachowana');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // z kroku 1 — wyjście z ekranu
    await tester.pumpAndSettle();
    expect(find.text('KOSZYK'), findsOneWidget);
  });

  testWidgets('zmiana strefy czyści termin', (tester) async {
    final repo = _Repo()..options = (_, _) => _opts(zones: 2);
    await _pump(tester, repo: repo);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00–09:00'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Wstecz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Strefa 2'));
    await tester.pumpAndSettle();
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(_enabled(tester, 'Dalej'), isFalse);
    expect(find.text('Wybierz termin dostawy.'), findsOneWidget);
  });

  testWidgets('klawiatura (260 px): przycisk nad klawiaturą, aktywne pole widoczne', (tester) async {
    await _pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.tap(_field('Telefon kontaktowy'));
    await tester.pumpAndSettle();
    _expectActionVisible(tester, 'Dalej', keyboard: 260);
    final field = tester.getRect(_field('Telefon kontaktowy'));
    final bar = tester.getRect(_btn('Dalej').first);
    expect(field.bottom, lessThanOrEqualTo(bar.top), reason: 'pole nad paskiem akcji');
    expect(field.top, greaterThanOrEqualTo(56 + 40 - 0.01), reason: 'pole pod paskiem postępu');
  });

  testWidgets('tekst 130 %: przycisk widoczny, każde pole osiągalne przejściem „Dalej" na klawiaturze', (tester) async {
    await _pump(tester, textScale: 1.3);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.tap(_field('Ulica i numer'));
    await tester.pumpAndSettle();
    for (final label in ['Kod pocztowy', 'Miejscowość', 'Telefon kontaktowy']) {
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final f = tester.getRect(_field(label));
      final bar = tester.getRect(_btn('Dalej').first);
      expect(f.top, greaterThanOrEqualTo(56 + 40 - 0.01), reason: '$label pod paskiem postępu');
      expect(f.bottom, lessThanOrEqualTo(bar.top + 0.01), reason: '$label nad paskiem akcji');
    }
    _expectActionVisible(tester, 'Dalej', keyboard: 260);
  });

  testWidgets('krok 1 przy 360 × 600 bez przewijania (pusty i wypełniony); 1280 px bez przepełnień', (tester) async {
    await _pump(tester);
    expect(_maxScroll(tester), 0);
    _expectActionVisible(tester, 'Dalej');
    await _fillStep1(tester);
    expect(_maxScroll(tester), 0);
    await _pump(tester, size: const Size(1280, 800));
    await _fillStep1(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pola ≥ 48 px, strefa i chipy terminów ≥ 48 px', (tester) async {
    await _pump(tester);
    await _fillStep1(tester);
    for (final l in ['Ulica i numer', 'Kod pocztowy', 'Miejscowość', 'Telefon kontaktowy']) {
      expect(tester.getSize(_field(l)).height, greaterThanOrEqualTo(48), reason: l);
    }
    expect(
      tester.getSize(find.ancestor(of: find.text('Dostawa'), matching: find.byType(InkWell)).first).height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(_btn('Dalej'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.ancestor(of: find.text('08:00–09:00'), matching: find.byType(InkWell)).first).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('„ogranicz ruch": przejście między krokami bez animacji; zwykły ruch ≤ 250 ms', (tester) async {
    await _pump(tester, reduce: true);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pump();
    expect(find.text('Krok 2 z 3 · Termin'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkout-step-1')), findsNothing, reason: 'bez przenikania');

    await _pump(tester, reduce: false);
    await _fillStep1(tester);
    await tester.tap(_btn('Dalej'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('checkout-step-1')), findsOneWidget, reason: 'przenikanie trwa');
    await tester.pump(const Duration(milliseconds: 151));
    expect(find.byKey(const ValueKey('checkout-step-1')), findsNothing, reason: 'koniec po ≤ 250 ms');
  });

  testWidgets('czytnik ekranu: pasek postępu i tryb testowy w jednej etykiecie', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, testMode: true, roles: const ['Tester']);
    expect(find.bySemanticsLabel(RegExp(r'^Krok 1 z 3: Adres\. Zamówienie testowe — bez opłaty')), findsOneWidget);
    handle.dispose();
  });

  test('model opcji dostawy: strefy aktywne, terminy bez sklepu, slotsOf', () {
    final o = _opts(zones: 2, days: 1, hours: 1);
    expect(o.zones.every((z) => z.isActive), isTrue);
    expect(o.slots.first.storeId, '');
    expect(o.slotsOf('z1').single.id, 's1-0-0');
    expect(o.slots.first.hours, '08:00–09:00');
    expect(
      DeliveryOptions.fromJson({'served': false, 'reason': 'not_served', 'zones': [], 'slots': [], 'round': null})
          .round,
      isNull,
    );
  });

  test('kształt żądania repozytorium: postalCode zawsze, lat/lng tylko podane', () async {
    final api = _RecordingApi();
    await OrderingRepository(api).checkout(
      cartId: 'c1',
      cartToken: 't',
      deliveryZoneId: 'z',
      timeSlotId: 's',
      deliveryAddress: 'a',
      contactPhone: 'p',
      idempotencyKey: 'k',
      postalCode: '34-721',
    );
    expect(api.body, containsPair('postalCode', '34-721'));
    expect(api.body!.containsKey('latitude'), isFalse);
    expect(api.headers, {'Idempotency-Key': 'k'});
    await OrderingRepository(api).getDeliveryOptions(_sid, '34-721', lat: 49.5, lng: 19.8);
    expect(api.path, '/ordering/storefronts/$_sid/delivery-options');
    expect(api.query, {'postalCode': '34-721', 'lat': 49.5, 'lng': 19.8});
  });
}

class _RecordingApi extends ApiClient {
  Map<String, dynamic>? body;
  Map<String, String>? headers;
  Map<String, dynamic>? query;
  String? path;

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers}) async {
    this.body = body as Map<String, dynamic>?;
    this.headers = headers;
    return _orderJson('online');
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    this.path = path;
    this.query = query;
    return {'served': false, 'zones': [], 'slots': [], 'round': null};
  }
}
