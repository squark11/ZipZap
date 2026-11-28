// Redesign, Etap 3 (E3-6) — logowanie, rejestracja, reset: wspólny układ z ilustracją, przełącznik trybu, błędy
// pod przyciskiem (bez znikających komunikatów), reguły walidacji bez zmian, układ 360 × 600 / 130 % / klawiatura,
// szeroki układ z panelem marki, brak martwego przycisku Google.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/auth/auth_controller.dart';
import 'package:zipzap/core/auth/auth_repository.dart';
import 'package:zipzap/core/auth/auth_state.dart';
import 'package:zipzap/core/config/public_config.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/features/account/forgot_password_screen.dart';
import 'package:zipzap/features/account/login_screen.dart';

import 'support/app_fonts.dart';

class _Auth extends AuthController {
  final calls = <String>[];
  ApiException? fail;

  @override
  AuthState build() => const AuthState(AuthStatus.anonymous);

  @override
  Future<void> login(String email, String password) async {
    calls.add('login $email');
    if (fail != null) throw fail!;
  }

  @override
  Future<void> register(String email, String password, String fullName, {String? captchaToken}) async {
    calls.add('register $email $fullName');
    if (fail != null) throw fail!;
  }
}

class _Repo extends AuthRepository {
  _Repo() : super(ApiClient());
  final sent = <String>[];
  @override
  Future<void> forgotPassword(String email) async => sent.add(email);
}

Future<_Auth> _pump(
  WidgetTester tester, {
  String start = '/login?redirect=/cel',
  Size size = const Size(360, 600),
  double textScale = 1,
  double keyboard = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  if (keyboard > 0) tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  final auth = _Auth();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        authRepositoryProvider.overrideWithValue(_Repo()),
        publicConfigProvider.overrideWith((_) async => PublicConfig()),
      ],
      child: MaterialApp.router(
        theme: ZzTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: true),
          child: child!,
        ),
        routerConfig: GoRouter(
          initialLocation: start,
          routes: [
            GoRoute(
              path: '/login',
              builder: (_, s) =>
                  ZzPage(maxWidth: 1040, child: LoginScreen(redirect: s.uri.queryParameters['redirect'])),
            ),
            GoRoute(
              path: '/forgot-password',
              builder: (_, s) => ZzPage(
                maxWidth: 1040,
                child: ForgotPasswordScreen(initialEmail: s.extra is String ? s.extra as String : null),
              ),
            ),
            GoRoute(
              path: '/cel',
              builder: (_, _) => const Scaffold(body: Text('CEL')),
            ),
            GoRoute(
              path: '/stores',
              builder: (_, _) => const Scaffold(body: Text('START')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

Finder _field(String label) => find.widgetWithText(TextField, label);
Finder _primary(String label) => find.widgetWithText(ElevatedButton, label);
Finder get _art => find.byWidgetPredicate(
  (w) =>
      w is SvgPicture &&
      w.bytesLoader is SvgAssetLoader &&
      (w.bytesLoader as SvgAssetLoader).assetName.contains('illustrations/'),
);

void main() {
  setUpAll(loadAppFonts);

  group('logowanie i rejestracja', () {
    testWidgets('przełącznik trybu: pola rejestracji, tytuł, błąd znika przy zmianie', (tester) async {
      await _pump(tester);
      expect(_field('Imię i nazwisko'), findsNothing);
      expect(find.text('Nie pamiętasz hasła?'), findsOneWidget);
      await tester.tap(_primary('Zaloguj się'));
      await tester.pump();
      expect(find.text('Podaj e-mail i hasło.'), findsOneWidget);

      await tester.tap(find.text('Rejestracja').last);
      await tester.pumpAndSettle();
      expect(find.text('Załóż konto'), findsOneWidget);
      expect(_field('Imię i nazwisko'), findsOneWidget);
      expect(_field('Powtórz hasło'), findsOneWidget);
      expect(find.text('Nie pamiętasz hasła?'), findsNothing);
      expect(find.text('Podaj e-mail i hasło.'), findsNothing, reason: 'błąd poprzedniego trybu znika');
      final sw = tester.getSemantics(find.text('Rejestracja').last);
      expect(sw.getSemanticsData().flagsCollection.isSelected, isNotNull);
    });

    testWidgets('reguły walidacji bez zmian, komunikaty pod przyciskiem (nie w znikającym pasku)', (tester) async {
      final auth = await _pump(tester);
      await tester.tap(find.text('Rejestracja').last);
      await tester.pumpAndSettle();
      Future<void> expectError(String msg) async {
        await tester.ensureVisible(_primary('Zarejestruj się'));
        await tester.tap(_primary('Zarejestruj się'));
        await tester.pump();
        expect(find.text(msg), findsOneWidget, reason: msg);
        expect(find.byType(SnackBar), findsNothing);
      }

      await expectError('Podaj e-mail i hasło.');
      await tester.enterText(_field('E-mail'), 'nowy@example.com');
      await tester.enterText(_field('Hasło'), '12345');
      await expectError('Podaj imię i nazwisko.');
      await tester.enterText(_field('Imię i nazwisko'), 'Jan Kowalski');
      await expectError('Hasło musi mieć co najmniej 6 znaków.');
      await tester.enterText(_field('Hasło'), '123456');
      await tester.enterText(_field('Powtórz hasło'), '123457');
      await expectError('Hasła nie są takie same.');
      expect(auth.calls, isEmpty);
      await tester.enterText(_field('Powtórz hasło'), '123456');
      await tester.ensureVisible(_primary('Zarejestruj się'));
      await tester.tap(_primary('Zarejestruj się'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['register nowy@example.com Jan Kowalski']);
      expect(find.text('CEL'), findsOneWidget);
    });

    testWidgets('błąd z serwera pod przyciskiem, czytnik ekranu go ogłasza', (tester) async {
      final auth = await _pump(tester);
      auth.fail = ApiException(code: 'auth', message: 'Nieprawidłowy e-mail lub hasło.', statusCode: 401);
      await tester.enterText(_field('E-mail'), 'a@b.pl');
      await tester.enterText(_field('Hasło'), 'zle');
      await tester.tap(_primary('Zaloguj się'));
      await tester.pumpAndSettle();
      expect(find.text('Nieprawidłowy e-mail lub hasło.'), findsOneWidget);
      final node = tester.getSemantics(find.text('Nieprawidłowy e-mail lub hasło.'));
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      expect(find.text('CEL'), findsNothing);
    });

    testWidgets('udane logowanie wraca do wskazanego celu; podpowiedzi autouzupełniania', (tester) async {
      final auth = await _pump(tester);
      expect(tester.widget<TextField>(_field('E-mail')).autofillHints, [AutofillHints.email]);
      expect(tester.widget<TextField>(_field('Hasło')).autofillHints, [AutofillHints.password]);
      await tester.enterText(_field('E-mail'), ' klient@example.com ');
      await tester.enterText(_field('Hasło'), 'Haslo123!');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(auth.calls, ['login klient@example.com']);
      expect(find.text('CEL'), findsOneWidget);
    });

    testWidgets('bez konfiguracji Google nie ma martwego przycisku', (tester) async {
      await _pump(tester);
      expect(find.text('Kontynuuj z Google'), findsNothing);
    });

    testWidgets('„Nie pamiętasz hasła?" przenosi wpisany e-mail', (tester) async {
      await _pump(tester);
      await tester.enterText(_field('E-mail'), 'ja@example.com');
      await tester.tap(find.text('Nie pamiętasz hasła?'));
      await tester.pumpAndSettle();
      expect(find.text('Nie pamiętasz hasła?'), findsOneWidget, reason: 'tytuł ekranu resetu');
      expect(tester.widget<TextField>(_field('E-mail')).controller!.text, 'ja@example.com');
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('360 × 600, tekst ${(scale * 100).round()} %: logowanie z ilustracją, przycisk bez przewijania', (
        tester,
      ) async {
        await _pump(tester, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(_art, findsOneWidget);
        expect(tester.getRect(_primary('Zaloguj się')).bottom, lessThanOrEqualTo(600));
      });
    }

    testWidgets('360 × 600: rejestracja bez ilustracji, przycisk bez przewijania', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Rejestracja').last);
      await tester.pumpAndSettle();
      expect(_art, findsNothing, reason: 'niski ekran — miejsce dla pól');
      expect(tester.getRect(_primary('Zarejestruj się')).bottom, lessThanOrEqualTo(600));
      expect(tester.takeException(), isNull);
    });

    testWidgets('360 × 600, tekst 130 %: rejestracja bez przepełnień (przewijana)', (tester) async {
      await _pump(tester, textScale: 1.3);
      await tester.tap(find.text('Rejestracja').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_primary('Zarejestruj się'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('otwarta klawiatura chowa ilustrację', (tester) async {
      await _pump(tester, size: const Size(390, 844), keyboard: 300);
      expect(_art, findsNothing);
    });

    testWidgets('1280 px: panel marki z ilustracją obok formularza o stałej szerokości', (tester) async {
      await _pump(tester, size: const Size(1280, 900));
      expect(find.text('Zakupy z dostawą pod drzwi'), findsOneWidget);
      expect(_art, findsOneWidget);
      final form = tester.getRect(_field('E-mail'));
      expect(form.width, lessThanOrEqualTo(420));
      expect(tester.getRect(_art).right, lessThan(form.left), reason: 'ilustracja po lewej');
      expect(tester.takeException(), isNull);
    });
  });

  group('reset hasła', () {
    testWidgets('formularz z ilustracją, po wysłaniu ilustracja sukcesu i kroki', (tester) async {
      await _pump(tester, start: '/forgot-password', size: const Size(390, 844));
      expect(_art, findsOneWidget);
      await tester.enterText(_field('E-mail'), 'ktos@example.com');
      await tester.tap(_primary('Wyślij link'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Sprawdź skrzynkę'), findsOneWidget);
      final art = tester.widget<SvgPicture>(_art);
      expect((art.bytesLoader as SvgAssetLoader).assetName, contains('state_success'));
      expect(find.text('Co dalej?'), findsOneWidget);
      expect(_primary('Wróć do logowania'), findsOneWidget);
      expect(find.text('Wyślij ponownie za 60 s'), findsOneWidget);
      await tester.pumpWidget(const SizedBox()); // zatrzymuje licznik
    });

    testWidgets('błąd walidacji pod przyciskiem', (tester) async {
      await _pump(tester, start: '/forgot-password');
      await tester.enterText(_field('E-mail'), 'bez-malpy');
      await tester.tap(_primary('Wyślij link'));
      await tester.pump();
      expect(find.text('Podaj poprawny adres e-mail.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
