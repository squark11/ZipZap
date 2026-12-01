// Logowanie Google w aplikacji: pokazywane tylko, gdy panel je włączył (Client ID); token ID od Google trafia do
// `POST /identity/google`, po sukcesie powrót jak przy zwykłym logowaniu; błędy jako komunikat pod przyciskiem.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/auth/auth_repository.dart';
import 'package:zipzap/core/auth/google/google_sign_in_service.dart';
import 'package:zipzap/core/config/public_config.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/features/account/login_screen.dart';
import 'package:zipzap/models/user.dart';

import 'support/app_fonts.dart';

class _FakeGoogle implements GoogleSignInService {
  final tokens = StreamController<String>.broadcast();
  final errs = StreamController<Object>.broadcast();
  String? initWith;
  bool failInit = false;

  @override
  Future<void> init(String clientId) async {
    initWith = clientId;
    if (failInit) throw StateError('origin not allowed');
  }

  @override
  Stream<String> get idTokens => tokens.stream;

  @override
  Stream<Object> get errors => errs.stream;

  @override
  Widget button({required double width}) =>
      SizedBox(key: const Key('google-button'), width: width, height: 44, child: const Text('Przycisk Google'));
}

class _Repo extends AuthRepository {
  _Repo() : super(ApiClient());
  final received = <String>[];
  bool reject = false;

  @override
  Future<AuthResult> google(String idToken) async {
    received.add(idToken);
    if (reject) throw ApiException(code: 'unauthorized', message: 'Nieprawidłowy token Google.', statusCode: 401);
    return AuthResult(
      accessToken: 'at',
      refreshToken: 'rt',
      user: AppUser(id: 'u1', email: 'klient@gmail.example', fullName: 'Klient', roles: const ['Customer']),
    );
  }
}

Future<(_FakeGoogle, _Repo, GoRouter)> _pump(
  WidgetTester tester, {
  PublicConfig config = const PublicConfig(
    googleClientId: '123-abc.apps.googleusercontent.com',
    googleSignInEnabled: true,
  ),
  Size size = const Size(375, 812),
  bool failInit = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues({});
  final google = _FakeGoogle()..failInit = failInit;
  final repo = _Repo();
  final router = GoRouter(
    initialLocation: '/login',
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/stores',
        builder: (_, _) => const Scaffold(body: Text('START')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        publicConfigProvider.overrideWith((_) async => config),
        authRepositoryProvider.overrideWith((_) => repo),
        googleSignInServiceProvider.overrideWithValue(google),
      ],
      child: MaterialApp.router(theme: ZzTheme.light(), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump();
  return (google, repo, router);
}

void main() {
  setUpAll(loadAppFonts);

  test('konfiguracja: Google tylko z włącznikiem i Client ID', () {
    expect(const PublicConfig(googleClientId: 'x', googleSignInEnabled: true).googleEnabled, isTrue);
    expect(const PublicConfig(googleClientId: 'x').googleEnabled, isFalse);
    expect(const PublicConfig(googleSignInEnabled: true, googleClientId: '  ').googleEnabled, isFalse);
    expect(
      PublicConfig.fromJson({'googleClientId': 'id', 'googleSignInEnabled': true}).googleEnabled,
      isTrue,
      reason: 'pola jak w /api/config/public',
    );
  });

  testWidgets('wyłączone w panelu: brak przycisku i „albo"', (tester) async {
    final (google, _, _) = await _pump(tester, config: const PublicConfig());
    expect(find.byKey(const Key('google-button')), findsNothing);
    expect(find.text('albo'), findsNothing);
    expect(google.initWith, isNull, reason: 'bez konfiguracji nie inicjalizujemy Google');
  });

  testWidgets('włączone: inicjalizacja z Client ID z panelu, „albo" i przycisk Google', (tester) async {
    final (google, _, _) = await _pump(tester);
    expect(google.initWith, '123-abc.apps.googleusercontent.com');
    expect(find.text('albo'), findsOneWidget);
    expect(find.byKey(const Key('google-button')), findsOneWidget);
  });

  testWidgets('token od Google → serwer → powrót jak po zwykłym logowaniu', (tester) async {
    final (google, repo, router) = await _pump(tester);
    google.tokens.add('google-id-token');
    await tester.pumpAndSettle();
    expect(repo.received, ['google-id-token']);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/stores');
  });

  testWidgets('serwer odrzuca token: komunikat pod przyciskiem, zostajemy na logowaniu', (tester) async {
    final (google, repo, router) = await _pump(tester);
    repo.reject = true;
    google.tokens.add('zly-token');
    await tester.pumpAndSettle();
    expect(find.text('Nieprawidłowy token Google.'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/login');
  });

  testWidgets('błąd Google (np. zamknięte okno): zrozumiały komunikat', (tester) async {
    final (google, _, _) = await _pump(tester);
    google.errs.add(StateError('popup_closed'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nie udało się zalogować przez Google'), findsOneWidget);
  });

  testWidgets('Google niedostępne (np. domena nie dodana w Google Cloud): informacja zamiast przycisku', (
    tester,
  ) async {
    await _pump(tester, failInit: true);
    await tester.pump();
    expect(find.byKey(const Key('google-button')), findsNothing);
    expect(find.textContaining('chwilowo niedostępne'), findsOneWidget);
  });

  testWidgets('360 × 600: z Google bez przepełnień', (tester) async {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    await _pump(tester, size: const Size(360, 600));
    FlutterError.onError = previous;
    expect(errors, isEmpty, reason: errors.join('\n'));
  });
}
