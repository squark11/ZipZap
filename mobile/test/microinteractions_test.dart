// E3-9 — komunikaty i mikrointerakcje: jednolity komunikat (ikona rodzaju, zastępuje poprzedni, błąd dłużej),
// podskok plakietki koszyka, cyfra licznika w górę/w dół, przenikanie zakładek 120 ms, znak sukcesu po złożeniu
// zamówienia; wszystko bez animacji przy „ogranicz ruch".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/router/app_router.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/core/widgets/connectivity_banner.dart';
import 'package:zipzap/features/cart/ordering_repository.dart';
import 'package:zipzap/features/catalog/catalog_repository.dart';
import 'package:zipzap/features/home/home_screen.dart';
import 'package:zipzap/features/onboarding/onboarding_state.dart';
import 'package:zipzap/features/orders/order_track_screen.dart';
import 'package:zipzap/features/search/search_screen.dart';
import 'package:zipzap/main.dart';
import 'package:zipzap/models/order.dart';
import 'package:zipzap/models/store.dart';

import 'support/app_fonts.dart';

Widget _host(Widget child, {bool reduce = false}) => MaterialApp(
  theme: ZzTheme.light(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

double _scaleOf(WidgetTester tester) => tester
    .widget<ScaleTransition>(find.descendant(of: find.byType(ZzBump), matching: find.byType(ScaleTransition)))
    .scale
    .value;

/// Licznik bez zewnętrznego stanu: przyciski zmieniają wartość lokalnie.
class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int q = 2;
  @override
  Widget build(BuildContext context) => ZzQtyStepper(
    quantity: q,
    itemLabel: 'Chleb',
    onMinus: () => setState(() => q--),
    onPlus: () => setState(() => q++),
  );
}

Offset _slideOf(WidgetTester tester, String text) => tester
    .widget<SlideTransition>(find.ancestor(of: find.text(text), matching: find.byType(SlideTransition)).first)
    .position
    .value;

class _Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      throw ApiException(code: 'network', message: 'offline');
  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers}) async =>
      null;
}

class _Catalog extends CatalogRepository {
  _Catalog() : super(ApiClient());
  @override
  Future<List<Store>> listStores({bool onlyActive = true, double? lat, double? lng, String? postalCode}) async => [];
}

class _Orders extends OrderingRepository {
  _Orders() : super(_Offline());
  @override
  Future<Order> getOrder(String orderId) async => Order.fromJson({
    'id': 'aaaaaaaa-0000-0000-0000-000000000001',
    'storeId': 's1',
    'status': 'Placed',
    'subtotal': 40.0,
    'commissionAmount': 0,
    'deliveryFee': 9.9,
    'total': 49.9,
    'currency': 'PLN',
    'deliveryZoneId': 'z1',
    'timeSlotId': 't1',
    'deliveryAddress': 'Raba Wyżna 12',
    'contactPhone': '600100200',
    'placedAtUtc': '2026-11-28T09:00:00Z',
    'items': const [],
    'history': const [],
    'paymentMode': 'test',
    'storeName': 'Rapacz Market',
  });
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pl_PL');
    await loadAppFonts();
  });

  group('Jednolity komunikat', () {
    Widget page(void Function(BuildContext) onTap) => _host(
      Builder(
        builder: (context) => ElevatedButton(onPressed: () => onTap(context), child: const Text('pokaż')),
      ),
    );

    testWidgets('ikona rodzaju i tekst; nowy komunikat zastępuje poprzedni', (tester) async {
      var n = 0;
      await tester.pumpWidget(
        page((c) => showZzMessage(c, 'Komunikat ${++n}', kind: n == 0 ? ZzMessageKind.success : ZzMessageKind.error)),
      );
      await tester.tap(find.text('pokaż'));
      await tester.pumpAndSettle();
      expect(find.text('Komunikat 1'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      await tester.tap(find.text('pokaż'));
      await tester.pumpAndSettle();
      expect(find.text('Komunikat 2'), findsOneWidget);
      expect(find.text('Komunikat 1'), findsNothing, reason: 'bez kolejki kilku pasków');
    });

    testWidgets('sukces 4 s, błąd 6 s (czas na przeczytanie)', (tester) async {
      await tester.pumpWidget(page((c) => showZzMessage(c, 'Zapisano', kind: ZzMessageKind.success)));
      await tester.tap(find.text('pokaż'));
      await tester.pumpAndSettle();
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).duration, const Duration(seconds: 4));
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

      await tester.pumpWidget(page((c) => showZzMessage(c, 'Błąd', kind: ZzMessageKind.error)));
      await tester.tap(find.text('pokaż'));
      await tester.pumpAndSettle();
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).duration, const Duration(seconds: 6));
    });

    test('ekrany nie budują już własnych pasków SnackBar', () async {
      // Każdy krótki komunikat idzie przez showZzMessage / zzMessageOn (core/ui/zz_feedback.dart).
      final offenders = <String>[];
      for (final f in await _dartFiles('lib/features')) {
        if (f.$2.contains('SnackBar(')) offenders.add(f.$1);
      }
      expect(offenders, isEmpty);
    });
  });

  group('Podskok plakietki', () {
    testWidgets('przy wzroście: 1 → 1,2 → 1 w 450 ms', (tester) async {
      await tester.pumpWidget(_host(const ZzBump(value: 1, child: Text('1'))));
      expect(_scaleOf(tester), 1);
      await tester.pumpWidget(_host(const ZzBump(value: 2, child: Text('2'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_scaleOf(tester), closeTo(1.2, 0.01));
      await tester.pump(const Duration(milliseconds: 250));
      expect(_scaleOf(tester), closeTo(1, 0.001));
    });

    testWidgets('przy spadku i przy „ogranicz ruch" — bez podskoku', (tester) async {
      await tester.pumpWidget(_host(const ZzBump(value: 3, child: Text('3'))));
      await tester.pumpWidget(_host(const ZzBump(value: 2, child: Text('2'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_scaleOf(tester), 1);

      await tester.pumpWidget(_host(const ZzBump(value: 2, child: Text('2')), reduce: true));
      await tester.pumpWidget(_host(const ZzBump(value: 5, child: Text('5')), reduce: true));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_scaleOf(tester), 1);
    });
    testWidgets('plakietka koszyka: jedna (akcent), z liczbą dla czytnika, podskakuje', (tester) async {
      await tester.pumpWidget(_host(const ZzCartBadge(count: 3)));
      expect(find.bySemanticsLabel('w koszyku: 3'), findsOneWidget);
      final box = tester.widget<Container>(
        find.descendant(of: find.byType(ZzCartBadge), matching: find.byType(Container)),
      );
      expect((box.decoration! as BoxDecoration).color, ZzColors.accent);
      expect(find.byType(ZzBump), findsOneWidget);
    });
  });

  group('Cyfra licznika', () {
    testWidgets('więcej — nowa cyfra wjeżdża od dołu; mniej — od góry; 120 ms', (tester) async {
      await tester.pumpWidget(_host(const _Counter()));
      await tester.tap(find.bySemanticsLabel('Więcej: Chleb'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(_slideOf(tester, '3').dy, greaterThan(0), reason: 'od dołu');
      expect(_slideOf(tester, '2').dy, lessThan(0), reason: 'stara wyjeżdża w górę');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('2'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Mniej: Chleb'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(_slideOf(tester, '2').dy, lessThan(0), reason: 'od góry');
      await tester.pumpAndSettle();
      expect(find.text('3'), findsNothing);
    });

    testWidgets('„ogranicz ruch": zmiana natychmiast', (tester) async {
      await tester.pumpWidget(_host(const _Counter(), reduce: true));
      await tester.tap(find.bySemanticsLabel('Więcej: Chleb'));
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });
  });

  group('Znak sukcesu', () {
    testWidgets('koło (120 ms), potem kreska znaku (130 ms); etykieta dla czytnika', (tester) async {
      await tester.pumpWidget(_host(const ZzSuccessMark(semanticsLabel: 'Zamówienie przyjęte')));
      expect(find.bySemanticsLabel('Zamówienie przyjęte'), findsOneWidget);
      expect(ZzSuccessMark.circle + ZzSuccessMark.check, const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 260));
      expect(tester.hasRunningAnimations, isFalse, reason: 'animacja kończy się po 250 ms');
    });

    testWidgets('„ogranicz ruch": od razu stan końcowy', (tester) async {
      await tester.pumpWidget(_host(const ZzSuccessMark(semanticsLabel: 'OK'), reduce: true));
      expect(tester.hasRunningAnimations, isFalse);
    });

    Future<void> track(WidgetTester tester, {Object? extra}) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(_Offline()),
            orderingRepositoryProvider.overrideWithValue(_Orders()),
          ],
          child: MaterialApp.router(
            theme: ZzTheme.light(),
            routerConfig: GoRouter(
              initialLocation: '/orders/aaaaaaaa-0000-0000-0000-000000000001',
              initialExtra: extra,
              routes: [
                GoRoute(
                  path: '/orders/:id',
                  builder: (_, s) => OrderTrackScreen(
                    orderId: s.pathParameters['id']!,
                    pollEvery: const Duration(minutes: 5),
                    justPlaced: s.extra == orderJustPlaced,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('śledzenie prosto po złożeniu: znak i podziękowanie nad kartą statusu', (tester) async {
      await track(tester, extra: orderJustPlaced);
      expect(find.byType(ZzSuccessMark), findsOneWidget);
      expect(find.text('Dziękujemy za zamówienie'), findsOneWidget);
      expect(find.text('Zamówienie przyjęte'), findsOneWidget, reason: 'nagłówek karty statusu, bez powtórzenia');
      expect(
        tester.getRect(find.text('Dziękujemy za zamówienie')).bottom,
        lessThan(tester.getRect(find.byType(ZzDeliveryCard)).top),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('zwykłe otwarcie śledzenia (lista, odświeżenie) — bez znaku', (tester) async {
      await track(tester);
      expect(find.byType(ZzSuccessMark), findsNothing);
      expect(find.byType(ZzDeliveryCard), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Zmiana zakładki', () {
    Future<ProviderContainer> launch(WidgetTester tester) async {
      FlutterSecureStorage.setMockInitialValues({OnboardingController.storageKey: '1'});
      tester.binding.platformDispatcher.defaultRouteNameTestValue = '/stores';
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(_Offline()),
          catalogRepositoryProvider.overrideWith((_) => _Catalog()),
          connectivityProvider.overrideWith((_) => Stream.value(true)),
        ],
      );
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const ZipZapApp()));
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      return c;
    }

    testWidgets('przenikanie 120 ms: przez chwilę oba ekrany, potem tylko nowy', (tester) async {
      final c = await launch(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      c.read(routerProvider).go('/search');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(HomeScreen), findsOneWidget, reason: 'stary ekran jeszcze znika');
      expect(find.byType(SearchScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(SearchScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('„ogranicz ruch": zmiana zakładki natychmiast', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final c = await launch(tester);
      c.read(routerProvider).go('/search');
      await tester.pump();
      await tester.pump();
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(SearchScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });
}

Future<List<(String, String)>> _dartFiles(String dir) async {
  final out = <(String, String)>[];
  await for (final e in Directory(dir).list(recursive: true)) {
    if (e is File && e.path.endsWith('.dart')) out.add((e.path, await e.readAsString()));
  }
  return out;
}
