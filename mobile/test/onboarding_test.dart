// E3-8 — ekran startowy i plansze powitalne: tylko przy pierwszym zwykłym uruchomieniu, pomijalne,
// wejście z kodu QR/linku i zalogowany klient je omijają; układ 360×600 (także tekst 130 %), „ogranicz ruch".
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/auth/auth_repository.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/router/app_router.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/widgets/connectivity_banner.dart';
import 'package:zipzap/core/widgets/zz_logo.dart';
import 'package:zipzap/features/catalog/catalog_repository.dart';
import 'package:zipzap/features/onboarding/onboarding_screen.dart';
import 'package:zipzap/features/onboarding/onboarding_state.dart';
import 'package:zipzap/features/splash/splash_screen.dart';
import 'package:zipzap/main.dart';
import 'package:zipzap/models/product.dart';
import 'package:zipzap/models/store.dart';
import 'package:zipzap/models/user.dart';

import 'support/app_fonts.dart';

const _storeId = '11111111-1111-1111-1111-111111111111';

final _store = Store.fromJson({
  'id': _storeId,
  'slug': 'rapacz-market',
  'name': 'Rapacz Market',
  'city': 'Raba Wyżna',
  'status': 'Open',
  'minimumOrderValue': 0,
  'isAcceptingOrders': true,
});

class _FakeCatalog extends CatalogRepository {
  _FakeCatalog() : super(ApiClient());

  @override
  Future<List<Store>> listStores({bool onlyActive = true, double? lat, double? lng, String? postalCode}) async => [
    _store,
  ];

  @override
  Future<Store> getStore(String idOrSlug) async {
    if (idOrSlug == _storeId || idOrSlug == 'rapacz-market') return _store;
    throw ApiException(code: 'not_found', message: 'Sklep nie istnieje.', statusCode: 404);
  }

  @override
  Future<List<Product>> listProducts(String storeId, {String? categoryId}) async => [
    Product.fromJson({
      'id': 'p1',
      'storeId': _storeId,
      'name': 'Chleb żytni',
      'price': 6.5,
      'unit': 'szt',
      'isAvailable': true,
    }),
  ];
}

class _FakeAuth extends AuthRepository {
  _FakeAuth() : super(ApiClient());

  @override
  Future<AuthResult> refresh(String refreshToken) async => refreshToken == 'rt'
      ? AuthResult(
          accessToken: 'at',
          refreshToken: 'rt',
          user: AppUser(id: 'u1', email: 'klient@example.com', fullName: 'Klient', roles: const ['Customer']),
        )
      : throw ApiException(code: 'x', message: 'x', statusCode: 401);
}

class _OfflineApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      throw ApiException(code: 'network', message: 'offline');

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers}) async =>
      null;
}

/// Jedno uruchomienie aplikacji z adresu [url] nad wspólnym (zamockowanym) magazynem.
Future<ProviderContainer> _launch(WidgetTester tester, String url) async {
  tester.binding.platformDispatcher.defaultRouteNameTestValue = url;
  final c = ProviderContainer(
    overrides: [
      apiClientProvider.overrideWithValue(_OfflineApi()),
      catalogRepositoryProvider.overrideWith((_) => _FakeCatalog()),
      authRepositoryProvider.overrideWith((_) => _FakeAuth()),
      connectivityProvider.overrideWith((_) => Stream.value(true)),
    ],
  );
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const ZipZapApp()));
  await _settle(tester);
  return c;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _close(WidgetTester tester, ProviderContainer c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
}

String _location(ProviderContainer c) => c.read(routerProvider).routerDelegate.currentConfiguration.uri.toString();

Future<String?> _stored() => const FlutterSecureStorage().read(key: OnboardingController.storageKey);

Finder _art(String part) => find.byWidgetPredicate(
  (w) =>
      w is SvgPicture && w.bytesLoader is SvgAssetLoader && (w.bytesLoader as SvgAssetLoader).assetName.contains(part),
);

void main() {
  setUpAll(loadAppFonts);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('Kiedy pokazać plansze', () {
    testWidgets('pierwsze uruchomienie: trzy plansze, „Dalej", na ostatniej „Zaczynamy" bez „Pomiń"', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await _launch(tester, '/');
      expect(_location(c), '/onboarding');
      expect(find.text(onboardingBoards[0].title), findsOneWidget);
      expect(_art('onboarding_1'), findsOneWidget);
      expect(find.bySemanticsLabel('Plansza 1 z 3'), findsOneWidget);

      await tester.tap(find.text('Dalej'));
      await _settle(tester);
      expect(find.text(onboardingBoards[1].title), findsOneWidget);
      expect(find.bySemanticsLabel('Plansza 2 z 3'), findsOneWidget);

      await tester.tap(find.text('Dalej'));
      await _settle(tester);
      expect(find.text(onboardingBoards[2].title), findsOneWidget);
      expect(find.text('Pomiń').hitTestable(), findsNothing, reason: 'na ostatniej planszy tylko „Zaczynamy"');

      await tester.tap(find.text('Zaczynamy'));
      await _settle(tester);
      expect(_location(c), '/stores');
      expect(await _stored(), '1');
      await _close(tester, c);
    });

    testWidgets('„Pomiń" od razu prowadzi na stronę główną; kolejne uruchomienie już bez plansz', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      var c = await _launch(tester, '/');
      await tester.tap(find.text('Pomiń'));
      await _settle(tester);
      expect(_location(c), '/stores');
      await _close(tester, c);

      c = await _launch(tester, '/');
      expect(_location(c), '/stores');
      expect(find.byType(OnboardingScreen), findsNothing);
      await _close(tester, c);
    });

    testWidgets('wejście z kodu QR omija plansze — teraz i przy następnym zwykłym uruchomieniu', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      var c = await _launch(tester, '/s/rapacz-market?src=qr');
      expect(_location(c), '/s/rapacz-market');
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.text('Chleb żytni'), findsOneWidget);
      expect(await _stored(), '1');
      await _close(tester, c);

      c = await _launch(tester, '/');
      expect(_location(c), '/stores');
      await _close(tester, c);
    });

    testWidgets('inne wejścia z linku (np. /search) też omijają plansze', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await _launch(tester, '/search');
      expect(_location(c), '/search');
      expect(find.byType(OnboardingScreen), findsNothing);
      await _close(tester, c);
    });

    testWidgets('zalogowany klient (zapamiętana sesja) nie widzi plansz', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      FlutterSecureStorage.setMockInitialValues({'zz_refresh_token': 'rt'});
      final c = await _launch(tester, '/');
      expect(_location(c), '/stores');
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(await _stored(), '1');
      await _close(tester, c);
    });

    testWidgets('po obejrzeniu adres /onboarding (np. „Wstecz") prowadzi na stronę główną', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      FlutterSecureStorage.setMockInitialValues({OnboardingController.storageKey: '1'});
      final c = await _launch(tester, '/');
      expect(_location(c), '/stores');
      c.read(routerProvider).go('/onboarding');
      await _settle(tester);
      expect(_location(c), '/stores');
      await _close(tester, c);
    });
  });

  group('Plansze — obsługa i układ', () {
    testWidgets('przesunięcie palcem zmienia planszę', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await _launch(tester, '/');
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await _settle(tester);
      expect(find.text(onboardingBoards[1].title), findsOneWidget);
      await _close(tester, c);
    });

    testWidgets('komputer: plansze da się przeciągnąć myszą', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await _launch(tester, '/');
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000, deviceKind: PointerDeviceKind.mouse);
      await _settle(tester);
      expect(find.text(onboardingBoards[1].title), findsOneWidget);
      await _close(tester, c);
    });

    testWidgets('„ogranicz ruch": „Dalej" zmienia planszę natychmiast', (tester) async {
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final c = await _launch(tester, '/');
      await tester.tap(find.text('Dalej'));
      await tester.pump();
      expect(find.text(onboardingBoards[1].title), findsOneWidget);
      expect(find.text(onboardingBoards[0].title), findsNothing);
      await _close(tester, c);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('360×600, tekst ${(scale * 100).round()} %: wszystkie plansze bez przepełnień i przewijania', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 600);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
        final errors = <String>[];
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.exceptionAsString());
        final c = await _launch(tester, '/');
        for (var i = 0; i < onboardingBoards.length; i++) {
          final title = find.text(onboardingBoards[i].title);
          expect(title, findsOneWidget);
          // Ilustracja, nagłówek, opis i przycisk widoczne razem — bez przewijania.
          expect(_art('onboarding_${i + 1}'), findsOneWidget, reason: 'ilustracja planszy ${i + 1}');
          final body = tester.getRect(find.text(onboardingBoards[i].body));
          final button = tester.getRect(find.byType(ElevatedButton));
          expect(body.bottom, lessThanOrEqualTo(button.top), reason: 'opis nad przyciskiem');
          expect(button.bottom, lessThanOrEqualTo(600));
          expect(button.height, greaterThanOrEqualTo(zzMinTouch));
          if (i < onboardingBoards.length - 1) {
            await tester.tap(find.text('Dalej'));
            await _settle(tester);
          }
        }
        FlutterError.onError = previous;
        expect(errors, isEmpty, reason: errors.join('\n---\n'));
        await _close(tester, c);
      });
    }

    testWidgets('1280 px: plansza w kolumnie do 520 px, nie na całą szerokość', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await _launch(tester, '/');
      expect(tester.getSize(find.byType(ElevatedButton)).width, lessThanOrEqualTo(520));
      await _close(tester, c);
    });
  });

  group('Ekran startowy', () {
    Widget host({bool reduce = false, Duration slowAfter = const Duration(seconds: 6)}) => ProviderScope(
      overrides: [authRepositoryProvider.overrideWith((_) => _FakeAuth())],
      child: MaterialApp(
        theme: ZzTheme.light(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: SplashScreen(slowAfter: slowAfter),
          ),
        ),
      ),
    );

    double opacityOf(WidgetTester tester, Finder child) => tester
        .widget<FadeTransition>(find.ancestor(of: child, matching: find.byType(FadeTransition)).first)
        .opacity
        .value;

    testWidgets('maskotka wjeżdża, potem logo; całość ≤ 1 200 ms', (tester) async {
      await tester.pumpWidget(host());
      final mascot = _art('mascot');
      final logo = find.byType(ZzLogo);
      expect(mascot, findsOneWidget);
      expect(opacityOf(tester, mascot), 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacityOf(tester, mascot), greaterThan(0));
      expect(opacityOf(tester, logo), 0, reason: 'logo po maskotce');
      await tester.pump(const Duration(milliseconds: 900));
      expect(opacityOf(tester, mascot), 1);
      expect(opacityOf(tester, logo), 1);
      expect(SplashScreen.intro, lessThanOrEqualTo(const Duration(milliseconds: 1200)));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('„ogranicz ruch": od razu stan końcowy', (tester) async {
      await tester.pumpWidget(host(reduce: true));
      await tester.pump();
      expect(opacityOf(tester, _art('mascot')), 1);
      expect(opacityOf(tester, find.byType(ZzLogo)), 1);
      expect(find.bySemanticsLabel('Dowózka.pl'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('długie łączenie: wskaźnik, a potem dopisek dla czytnika ekranu', (tester) async {
      await tester.pumpWidget(host(slowAfter: const Duration(seconds: 2)));
      const slowText = 'Łączymy się z serwerem — to może chwilę potrwać.';
      expect(find.text(slowText), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      final spinner = tester.widget<AnimatedOpacity>(
        find.ancestor(of: find.byType(CircularProgressIndicator), matching: find.byType(AnimatedOpacity)),
      );
      expect(spinner.opacity, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(slowText), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
