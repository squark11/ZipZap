// E3-10 — zakładka „Szukaj": sklepy po nazwie i miejscowości (F-7: bez produktów ze wszystkich sklepów), liczba wyników
// dla czytnika, „Wyczyść", pusty wynik z podpowiedzią o wyszukiwarce w sklepie, filtr kodu pocztowego, błąd bez
// tekstu wyjątku, przejście do sklepu, 360 × 600 przy tekście 130 %.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/features/catalog/catalog_repository.dart';
import 'package:zipzap/features/home/home_providers.dart';
import 'package:zipzap/features/search/search_screen.dart';
import 'package:zipzap/models/store.dart';

import 'support/app_fonts.dart';

Store _store(String id, String name, String city) => Store.fromJson({
  'id': id,
  'slug': 's-$id',
  'name': name,
  'city': city,
  'status': 'Open',
  'minimumOrderValue': 30,
  'isAcceptingOrders': true,
});

final _stores = [
  _store('1', 'Rapacz Market', 'Raba Wyżna'),
  _store('2', 'Piekarnia Poranek', 'Rabka-Zdrój'),
  _store('3', 'Sklep Zielony', 'Spytkowice'),
];

class _Catalog extends CatalogRepository {
  _Catalog(this.result) : super(ApiClient());
  final Future<List<Store>> Function() result;
  String? lastPostal;

  @override
  Future<List<Store>> listStores({bool onlyActive = true, double? lat, double? lng, String? postalCode}) {
    lastPostal = postalCode;
    return result();
  }
}

Future<_Catalog> _pump(
  WidgetTester tester, {
  Future<List<Store>> Function()? result,
  String? postal,
  Size size = const Size(375, 812),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final catalog = _Catalog(result ?? () async => _stores);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        catalogRepositoryProvider.overrideWith((_) => catalog),
        if (postal != null) postalFilterProvider.overrideWith((_) => postal),
      ],
      child: MaterialApp.router(
        theme: ZzTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: true),
          child: child!,
        ),
        routerConfig: GoRouter(
          initialLocation: '/search',
          routes: [
            GoRoute(path: '/search', builder: (_, _) => const SearchScreen()),
            GoRoute(
              path: '/stores/:id',
              builder: (_, s) => Scaffold(body: Text('SKLEP ${s.pathParameters['id']}')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return catalog;
}

void main() {
  setUpAll(loadAppFonts);

  test('liczba sklepów po polsku', () {
    expect(storesCountLabel(1), '1 sklep');
    expect(storesCountLabel(2), '2 sklepy');
    expect(storesCountLabel(4), '4 sklepy');
    expect(storesCountLabel(5), '5 sklepów');
    expect(storesCountLabel(12), '12 sklepów');
    expect(storesCountLabel(14), '14 sklepów');
    expect(storesCountLabel(22), '22 sklepy');
    expect(storesCountLabel(0), '0 sklepów');
  });

  testWidgets('bez frazy: wszystkie sklepy z nagłówkiem; fraza bez polskich znaków zawęża i podaje liczbę', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Sklepy w okolicy'), findsOneWidget);
    expect(find.byType(ZzStoreCard), findsNWidgets(3));

    await tester.enterText(find.byType(TextField), 'raba');
    await tester.pump();
    expect(find.byType(ZzStoreCard), findsOneWidget);
    expect(find.text('Wyniki: 1 sklep'), findsOneWidget);
    final header = tester.getSemantics(find.text('Wyniki: 1 sklep'));
    expect(header.flagsCollection.isHeader, isTrue);

    await tester.enterText(find.byType(TextField), 'rab');
    await tester.pump();
    expect(find.text('Wyniki: 2 sklepy'), findsOneWidget, reason: 'Raba Wyżna i Rabka-Zdrój');
  });

  testWidgets('„Wyczyść" w polu: jedno dotknięcie przywraca pełną listę', (tester) async {
    await _pump(tester);
    expect(find.byTooltip('Wyczyść'), findsNothing, reason: 'puste pole — bez przycisku');
    await tester.enterText(find.byType(TextField), 'zielony');
    await tester.pump();
    expect(find.byType(ZzStoreCard), findsOneWidget);
    await tester.tap(find.byTooltip('Wyczyść'));
    await tester.pump();
    expect(find.byType(ZzStoreCard), findsNWidgets(3));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('brak wyników: podpowiedź o wyszukiwarce w sklepie i „Wyczyść wyszukiwanie"', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), 'mleko');
    await tester.pump();
    expect(find.text('Nic nie znaleźliśmy'), findsOneWidget);
    expect(find.textContaining('Szukasz produktu? Otwórz sklep'), findsOneWidget);
    await tester.tap(find.text('Wyczyść wyszukiwanie'));
    await tester.pump();
    expect(find.byType(ZzStoreCard), findsNWidgets(3));
  });

  testWidgets('filtr kodu pocztowego: nagłówek i podpowiedź mówią, wśród jakich sklepów szukamy', (tester) async {
    final catalog = await _pump(tester, postal: '34-721');
    expect(catalog.lastPostal, '34-721');
    expect(find.text('Dowożą pod kod 34-721'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pump();
    expect(find.textContaining('dowożących pod kod 34-721'), findsOneWidget);
  });

  testWidgets('żaden sklep nie dowozi pod kod: informacja, gdzie zmienić kod', (tester) async {
    await _pump(tester, postal: '00-950', result: () async => []);
    expect(find.text('Brak sklepów'), findsOneWidget);
    expect(find.textContaining('Kod zmienisz na Starcie'), findsOneWidget);
  });

  testWidgets('błąd sieci: komunikat z API albo zrozumiały tekst — nigdy treść wyjątku', (tester) async {
    await _pump(tester, result: () async => throw StateError('SocketException: boom'));
    expect(find.textContaining('Nie udało się wczytać sklepów'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('błąd z API: jego komunikat', (tester) async {
    await _pump(
      tester,
      result: () async => throw ApiException(code: 'network', message: 'Brak połączenia z serwerem.'),
    );
    expect(find.text('Brak połączenia z serwerem.'), findsOneWidget);
  });

  test('błąd serwera bez numeru (503), brak sieci — komunikat klienta API', () {
    expect(
      storesErrorText(ApiException(code: 'http', message: 'Wystąpił błąd (503). Spróbuj ponownie.', statusCode: 503)),
      'Serwer chwilowo nie odpowiada. Spróbuj ponownie za chwilę.',
    );
    expect(storesErrorText(ApiException(code: 'network', message: 'Brak połączenia.')), 'Brak połączenia.');
    expect(storesErrorText(StateError('x')), startsWith('Nie udało się wczytać sklepów'));
  });

  testWidgets('puste pole: bez przycisku „Wyczyść" i pełna podpowiedź', (tester) async {
    await _pump(tester, size: const Size(360, 640));
    expect(find.byTooltip('Wyczyść'), findsNothing);
    final hint = tester.widget<TextField>(find.byType(TextField)).decoration!;
    expect(hint.suffixIcon, isNull, reason: 'bez zarezerwowanego miejsca — podpowiedź się nie ucina');
  });

  testWidgets('dotknięcie karty otwiera sklep', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Piekarnia Poranek'));
    await tester.pumpAndSettle();
    expect(find.text('SKLEP 2'), findsOneWidget);
  });

  testWidgets('360 × 600, tekst 130 %: pole, nagłówek i pierwsza karta bez przepełnień', (tester) async {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    await _pump(tester, size: const Size(360, 600), textScale: 1.3);
    await tester.enterText(find.byType(TextField), 'rab');
    await tester.pump();
    FlutterError.onError = previous;
    expect(errors, isEmpty, reason: errors.join('\n'));
    expect(find.byTooltip('Wyczyść'), findsOneWidget);
    expect(tester.getRect(find.byType(ZzStoreCard).first).top, lessThan(600));
  });
}
