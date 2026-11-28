// Redesign, Etap 3 (E3-5) — zakładka „Zamówienia" i śledzenie: sekcje „W toku"/„Wcześniejsze", karta z terminem
// dostawy i sklepem (w sieci — nazwa sieci), stany pusty/błąd, karta statusu z płynną zmianą przy odświeżeniu,
// dopisek po nieudanym cichym odświeżeniu, koniec odpytywania po dostawie, układ 360 × 600 i tekst 130 %.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/core/util/format.dart';
import 'package:zipzap/features/cart/ordering_repository.dart';
import 'package:zipzap/features/orders/my_orders_screen.dart';
import 'package:zipzap/features/orders/order_track_screen.dart';
import 'package:zipzap/models/order.dart';

import 'support/app_fonts.dart';

String _today() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _json({
  String id = 'aaaaaaaa-0000-0000-0000-000000000001',
  String status = 'Picking',
  String? storeName = 'Rapacz Market',
  String paymentMode = 'online',
  List<Map<String, dynamic>> history = const [],
  bool window = true,
}) => {
  'id': id,
  'storeId': '22222222-2222-2222-2222-222222222222',
  'status': status,
  'subtotal': 40.0,
  'commissionAmount': 0,
  'deliveryFee': 9.9,
  'total': 49.9,
  'currency': 'PLN',
  'deliveryZoneId': 'z1',
  'timeSlotId': 's1',
  'deliveryAddress': 'Raba Wyżna 12, 34-721 Raba Wyżna',
  'contactPhone': '600100200',
  'placedAtUtc': '2026-11-28T09:00:00Z',
  'items': [
    {'productId': 'p1', 'productName': 'Chleb wiejski', 'unitPrice': 6.0, 'quantity': 2, 'lineTotal': 12.0},
    {'productId': 'p2', 'productName': 'Masło 200 g', 'unitPrice': 9.33, 'quantity': 3, 'lineTotal': 28.0},
  ],
  'history': history,
  if (window) 'deliveryDate': _today(),
  if (window) 'deliveryStartTime': '13:00:00',
  if (window) 'deliveryEndTime': '15:00:00',
  'paymentMode': paymentMode,
  'storeName': ?storeName,
};

Order _order({
  String id = 'aaaaaaaa-0000-0000-0000-000000000001',
  String status = 'Picking',
  String? storeName = 'Rapacz Market',
  String paymentMode = 'online',
  List<Map<String, dynamic>> history = const [],
  bool window = true,
}) => Order.fromJson(
  _json(id: id, status: status, storeName: storeName, paymentMode: paymentMode, history: history, window: window),
);

class _Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      throw ApiException(code: 'network', message: 'offline');
}

class _Repo extends OrderingRepository {
  _Repo() : super(_Offline());
  Future<List<Order>> Function() list = () async => [];

  /// Kolejne odczyty jednego zamówienia (ostatni element powtarza się).
  List<Object> reads = [];
  int getCalls = 0;

  @override
  Future<List<Order>> listMyOrders() => list();

  @override
  Future<Order> getOrder(String orderId) async {
    getCalls++;
    final r = reads[(getCalls - 1).clamp(0, reads.length - 1)];
    if (r is Order) return r;
    throw r;
  }
}

Future<_Repo> _pump(
  WidgetTester tester,
  String start, {
  _Repo? repo,
  Size size = const Size(360, 600),
  double textScale = 1,
  bool reduce = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final r = repo ?? _Repo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(_Offline()), orderingRepositoryProvider.overrideWithValue(r)],
      child: MaterialApp.router(
        theme: ZzTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: reduce),
          child: child!,
        ),
        routerConfig: GoRouter(
          initialLocation: start,
          routes: [
            GoRoute(
              path: '/stores',
              builder: (_, _) => const Scaffold(body: Text('START')),
            ),
            GoRoute(path: '/orders', builder: (_, _) => const MyOrdersScreen()),
            GoRoute(
              path: '/orders/:id',
              builder: (_, s) =>
                  OrderTrackScreen(orderId: s.pathParameters['id']!, pollEvery: const Duration(seconds: 1)),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return r;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pl_PL');
    await loadAppFonts();
  });

  group('model', () {
    test('storeName, w toku, liczba sztuk, kiedy dostarczono', () {
      final o = _order(
        status: 'Delivered',
        history: [
          {'fromStatus': 'InDelivery', 'toStatus': 'Delivered', 'changedAtUtc': '2026-11-28T13:42:00Z'},
        ],
      );
      expect(o.storeName, 'Rapacz Market');
      expect(o.isActive, isFalse);
      expect(o.itemCount, 5);
      expect(o.deliveredAtUtc, DateTime.utc(2026, 11, 28, 13, 42));
      expect(orderWhenLabel(o), startsWith('Dostarczono '));
      expect(_order(storeName: null).storeName, isNull, reason: 'starsze API bez nazwy');
      expect(Order.fromJson(_json()..['storeName'] = '  ').storeName, isNull);
      expect(orderWhenLabel(_order()), 'Dostawa: Dziś, 13:00–15:00');
      expect(orderWhenLabel(_order(status: 'Cancelled')), startsWith('Złożono '));
      expect(orderWhenLabel(_order(window: false)), startsWith('Złożono '));
    });
  });

  group('lista zamówień', () {
    testWidgets('sekcje W toku / Wcześniejsze, karta z sklepem, terminem, produktami i kwotą', (tester) async {
      final repo = _Repo()
        ..list = () async => [
          _order(id: 'aaaaaaaa-1', status: 'Picking', paymentMode: 'test'),
          _order(id: 'bbbbbbbb-2', status: 'Completed'),
          _order(id: 'cccccccc-3', status: 'Cancelled', storeName: null),
        ];
      await _pump(tester, '/orders', repo: repo);
      await tester.pumpAndSettle();

      expect(find.text('W toku'), findsOneWidget);
      expect(find.text('Wcześniejsze'), findsOneWidget);
      expect(find.text('Rapacz Market'), findsNWidgets(2));
      expect(find.text('Zamówienie nr cccccccc'), findsOneWidget, reason: 'bez nazwy sklepu — numer');
      // W toku i zakończone bez znacznika dostawy pokazują termin; anulowane — datę złożenia.
      expect(find.text('Dostawa: Dziś, 13:00–15:00'), findsNWidgets(2));
      expect(find.textContaining('Złożono '), findsOneWidget);
      expect(find.text('5 produktów · ${zl(49.9)}'), findsNWidgets(3));
      expect(find.text('Testowe'), findsOneWidget);
      expect(find.text('Kompletowane'), findsOneWidget);
      // W toku jest nad wcześniejszymi.
      expect(tester.getTopLeft(find.text('W toku')).dy, lessThan(tester.getTopLeft(find.text('Wcześniejsze')).dy));
      final card = tester.getSemantics(find.byType(ZzOrderCard).first);
      expect(card.label, contains('status: Kompletowane'));
      expect(card.label, contains('zamówienie testowe'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tylko zakończone → jedna sekcja „Twoje zamówienia"', (tester) async {
      final repo = _Repo()..list = () async => [_order(status: 'Delivered')];
      await _pump(tester, '/orders', repo: repo);
      await tester.pumpAndSettle();
      expect(find.text('Twoje zamówienia'), findsOneWidget);
      expect(find.text('W toku'), findsNothing);
    });

    testWidgets('pusty stan prowadzi do zakupów', (tester) async {
      await _pump(tester, '/orders');
      await tester.pumpAndSettle();
      expect(find.text('Nie masz jeszcze zamówień'), findsOneWidget);
      await tester.tap(find.text('Zacznij zakupy'));
      await tester.pumpAndSettle();
      expect(find.text('START'), findsOneWidget);
    });

    testWidgets('błąd: zrozumiały komunikat i ponowienie', (tester) async {
      var fail = true;
      final repo = _Repo()
        ..list = () async {
          if (fail) throw StateError('boom');
          return [_order()];
        };
      await _pump(tester, '/orders', repo: repo);
      await tester.pumpAndSettle();
      expect(find.textContaining('Nie udało się wczytać zamówień'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing, reason: 'bez technicznego tekstu wyjątku');
      fail = false;
      await tester.tap(find.text('Spróbuj ponownie'));
      await tester.pumpAndSettle();
      expect(find.text('Rapacz Market'), findsOneWidget);
    });

    testWidgets('dotknięcie karty otwiera śledzenie, powrót odświeża listę', (tester) async {
      var listCalls = 0;
      final repo = _Repo()
        ..list = () async {
          listCalls++;
          return [_order(status: listCalls == 1 ? 'Picking' : 'InDelivery')];
        }
        ..reads = [_order(status: 'InDelivery')];
      await _pump(tester, '/orders', repo: repo);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ZzOrderCard));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Kierowca jest w drodze'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget, reason: 'otwarte z listy — strzałka wstecz, nie „zamknij"');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(listCalls, 2);
      expect(find.text('W dostawie'), findsOneWidget);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('360 × 600, tekst ${(scale * 100).round()} %: bez przepełnień', (tester) async {
        final repo = _Repo()
          ..list = () async => [
            _order(id: 'aaaaaaaa-1', status: 'ReadyForPickup', paymentMode: 'test'),
            _order(id: 'bbbbbbbb-2', status: 'Delivered', storeName: 'Bardzo długa nazwa sklepu spożywczego Rapacz'),
          ];
        await _pump(tester, '/orders', repo: repo, textScale: scale);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ZzOrderCard), findsNWidgets(2));
      });
    }
  });

  group('śledzenie', () {
    testWidgets('karta statusu: nagłówek, termin, runda; oś z „W trakcie"', (tester) async {
      final repo = _Repo()..reads = [_order(status: 'Picking')];
      await _pump(tester, '/orders/x', repo: repo);
      expect(find.text('Kompletujemy Twoje zakupy'), findsOneWidget);
      expect(find.text('Termin dostawy'), findsOneWidget);
      expect(find.text('Dziś, 13:00–15:00'), findsOneWidget);
      expect(find.text('W trakcie'), findsOneWidget);
      expect(find.textContaining('Rapacz Market · nr aaaaaaaa'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget, reason: 'wejście bez historii (po zamówieniu) — „zamknij"');
      expect(tester.takeException(), isNull);
    });

    testWidgets('zmiana statusu przy odświeżeniu: nowy nagłówek ogłaszany czytnikowi, płynne przejście', (
      tester,
    ) async {
      final repo = _Repo()..reads = [_order(status: 'Picking'), _order(status: 'InDelivery')];
      await _pump(tester, '/orders/x', repo: repo, reduce: false);
      expect(find.text('Kompletujemy Twoje zakupy'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1)); // tyknięcie odpytywania
      await tester.pump(); // odczyt
      await tester.pump(const Duration(milliseconds: 100)); // w trakcie przejścia — oba nagłówki
      expect(find.text('Kierowca jest w drodze'), findsOneWidget);
      expect(find.text('Kompletujemy Twoje zakupy'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Kompletujemy Twoje zakupy'), findsNothing);
      final live = tester.getSemantics(find.text('Kierowca jest w drodze'));
      expect(live.label, contains('Kierowca jest w drodze'));
      expect(live.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    });

    testWidgets('ogranicz ruch: zmiana statusu bez animacji', (tester) async {
      final repo = _Repo()..reads = [_order(status: 'Picking'), _order(status: 'InDelivery')];
      await _pump(tester, '/orders/x', repo: repo);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump();
      expect(find.text('Kompletujemy Twoje zakupy'), findsNothing);
      expect(find.text('Kierowca jest w drodze'), findsOneWidget);
    });

    testWidgets('nieudane ciche odświeżenie: dane zostają, dopisek; kolejne udane go zdejmuje', (tester) async {
      final repo = _Repo()
        ..reads = [
          _order(status: 'Picking'),
          ApiException(code: 'network', message: 'offline'),
          _order(status: 'Picking'),
        ];
      await _pump(tester, '/orders/x', repo: repo);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Kompletujemy Twoje zakupy'), findsOneWidget);
      expect(find.textContaining('Nie udało się odświeżyć statusu'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('Nie udało się odświeżyć statusu'), findsNothing);
    });

    testWidgets('po dostawie odpytywanie się kończy', (tester) async {
      final repo = _Repo()..reads = [_order(status: 'InDelivery'), _order(status: 'Delivered')];
      await _pump(tester, '/orders/x', repo: repo);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Zakupy dostarczone'), findsOneWidget);
      final calls = repo.getCalls;
      await tester.pump(const Duration(seconds: 5));
      expect(repo.getCalls, calls, reason: 'stan końcowy — bez dalszych zapytań');
    });

    testWidgets('anulowane: czerwona karta, bez osi i terminu', (tester) async {
      final repo = _Repo()..reads = [_order(status: 'Cancelled')];
      await _pump(tester, '/orders/x', repo: repo);
      expect(find.text('Zamówienie anulowane'), findsOneWidget);
      expect(find.byType(OrderTimeline), findsNothing);
      expect(find.text('Termin dostawy'), findsNothing);
    });

    testWidgets('błąd pierwszego odczytu: komunikat i ponowienie', (tester) async {
      final repo = _Repo()..reads = [StateError('x'), _order()];
      await _pump(tester, '/orders/x', repo: repo);
      expect(find.textContaining('Nie udało się wczytać zamówienia'), findsOneWidget);
      await tester.tap(find.text('Spróbuj ponownie'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Kompletujemy Twoje zakupy'), findsOneWidget);
    });

    testWidgets('zamówienie testowe: „Wartość zamówienia" zamiast „Razem"', (tester) async {
      final repo = _Repo()..reads = [_order(paymentMode: 'test')];
      await _pump(tester, '/orders/x', repo: repo);
      await tester.scrollUntilVisible(find.text('Wartość zamówienia'), 200);
      expect(find.text('Razem'), findsNothing);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('360 × 600, tekst ${(scale * 100).round()} %: bez przepełnień, termin widoczny bez przewijania', (
        tester,
      ) async {
        final repo = _Repo()..reads = [_order(status: 'ReadyForPickup', paymentMode: 'test')];
        await _pump(tester, '/orders/x', repo: repo, textScale: scale);
        expect(tester.takeException(), isNull);
        final r = tester.getRect(find.text('Dziś, 13:00–15:00'));
        expect(r.bottom, lessThan(600));
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
