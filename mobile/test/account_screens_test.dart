// Redesign, Etap 3 (E3-7) — Konto, adresy, powiadomienia, opinie, zmiana hasła: sekcje i licznik, karta i
// formularz adresu (reguły bez zmian, błędy w formularzu, usuwanie z potwierdzeniem, błąd akcji widoczny),
// powiadomienia (sekcje, opis, dotknięcie → przeczytane + zamówienie), błędy formularzy pod przyciskiem,
// układ 360 × 600 przy 130 %.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zipzap/core/api/api_client.dart';
import 'package:zipzap/core/api/api_exception.dart';
import 'package:zipzap/core/auth/auth_controller.dart';
import 'package:zipzap/core/auth/auth_repository.dart';
import 'package:zipzap/core/auth/auth_state.dart';
import 'package:zipzap/core/config/public_config.dart';
import 'package:zipzap/core/providers.dart';
import 'package:zipzap/core/theme/theme_mode_controller.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';
import 'package:zipzap/features/account/account_screen.dart';
import 'package:zipzap/features/account/addresses_screen.dart';
import 'package:zipzap/features/account/change_password_screen.dart';
import 'package:zipzap/features/account/verify_email_card.dart';
import 'package:zipzap/features/cart/ordering_repository.dart';
import 'package:zipzap/features/feedback/feedback_repository.dart';
import 'package:zipzap/features/feedback/feedback_screen.dart';
import 'package:zipzap/features/notifications/notifications_repository.dart';
import 'package:zipzap/features/notifications/notifications_screen.dart';
import 'package:zipzap/models/address.dart';
import 'package:zipzap/models/notification.dart';
import 'package:zipzap/models/user.dart';

import 'support/app_fonts.dart';

class _Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      throw ApiException(code: 'network', message: 'offline');
}

class _User extends AuthController {
  @override
  AuthState build() => AuthState(
    AuthStatus.authenticated,
    AppUser(id: 'u1', email: 'anna.nowak@example.test', fullName: 'Anna Nowak', roles: const ['Customer']),
  );
}

class _Theme extends ThemeModeController {
  @override
  ThemeMode build() => ThemeMode.system;
  @override
  Future<void> setMode(ThemeMode mode) async => state = mode;
}

Address _addr(String id, {bool def = false, String label = 'Dom'}) => Address(
  id: id,
  label: label,
  street: 'Raba Wyżna',
  buildingNo: '12',
  postalCode: '34-721',
  city: 'Raba Wyżna',
  notes: id == 'a1' ? 'Brama od podwórza' : null,
  isDefault: def,
);

class _Ordering extends OrderingRepository {
  _Ordering() : super(_Offline());
  List<Address> addresses = [];
  final saved = <(Map<String, dynamic>, String?)>[];
  final deleted = <String>[];
  Object? failDefault;
  Object? failSave;

  @override
  Future<List<Address>> listAddresses() async => [...addresses];
  @override
  Future<Address> saveAddress(Map<String, dynamic> body, {String? id}) async {
    if (failSave != null) throw failSave!;
    saved.add((body, id));
    final a = _addr(id ?? 'new', label: body['label'] as String);
    addresses = [...addresses.where((x) => x.id != a.id), a];
    return a;
  }

  @override
  Future<void> deleteAddress(String id) async {
    deleted.add(id);
    addresses = addresses.where((a) => a.id != id).toList();
  }

  @override
  Future<void> setDefaultAddress(String id) async {
    if (failDefault != null) throw failDefault!;
  }
}

AppNotification _n(String id, String template, {bool read = false, String payload = '{}'}) => AppNotification(
  id: id,
  template: template,
  payload: payload,
  status: 'Sent',
  isRead: read,
  createdAtUtc: DateTime.utc(2026, 11, 28, 10),
);

class _Notifs extends NotificationsRepository {
  _Notifs() : super(_Offline());
  List<AppNotification> items = [];
  final marked = <String>[];
  Object? fail;
  @override
  Future<List<AppNotification>> listMine({int take = 50}) async {
    if (fail != null) throw fail!;
    return [...items];
  }

  @override
  Future<void> markRead(String id) async {
    marked.add(id);
    items = [for (final n in items) n.id == id ? _n(n.id, n.template, read: true, payload: n.payload) : n];
  }
}

class _Feedback extends FeedbackRepository {
  _Feedback() : super(_Offline());
  final sent = <String>[];
  @override
  Future<void> submit({
    required String type,
    required String message,
    String? contactEmail,
    String? storeId,
    String? screen,
    String? captchaToken,
  }) async => sent.add('$type: $message');
}

class _Auth extends AuthRepository {
  _Auth() : super(_Offline());
  ApiException? fail;
  @override
  Future<void> changePassword(String currentPassword, String newPassword) async {
    if (fail != null) throw fail!;
  }
}

class _Deps {
  final ordering = _Ordering();
  final notifs = _Notifs();
  final feedback = _Feedback();
  final auth = _Auth();
}

Future<_Deps> _pump(
  WidgetTester tester,
  String start, {
  _Deps? deps,
  Size size = const Size(360, 600),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final d = deps ?? _Deps();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(_Offline()),
        authControllerProvider.overrideWith(_User.new),
        orderingRepositoryProvider.overrideWithValue(d.ordering),
        notificationsRepositoryProvider.overrideWithValue(d.notifs),
        feedbackRepositoryProvider.overrideWithValue(d.feedback),
        authRepositoryProvider.overrideWithValue(d.auth),
        themeModeProvider.overrideWith(_Theme.new),
        emailVerifiedProvider.overrideWith((_) async => true),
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
              path: '/start',
              builder: (_, _) => const Scaffold(body: Text('START')),
            ),
            GoRoute(path: '/account', builder: (_, _) => const AccountScreen()),
            GoRoute(path: '/addresses', builder: (_, _) => const AddressesScreen()),
            GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
            GoRoute(
              path: '/feedback',
              builder: (_, _) => const FeedbackScreen(screen: 'account'),
            ),
            GoRoute(path: '/change-password', builder: (_, _) => const ChangePasswordScreen()),
            GoRoute(
              path: '/orders',
              builder: (_, _) => const Scaffold(body: Text('ZAMÓWIENIA')),
            ),
            GoRoute(
              path: '/orders/:id',
              builder: (_, s) => Scaffold(body: Text('ZAMÓWIENIE ${s.pathParameters['id']}')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return d;
}

Future<void> _pushFrom(WidgetTester tester, String path) async {
  GoRouter.of(tester.element(find.text('START'))).push(path);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pl_PL');
    await loadAppFonts();
  });

  test('inicjały z imienia i nazwiska', () {
    expect(ZzProfileHeader.initials('Anna Nowak'), 'AN');
    expect(ZzProfileHeader.initials('  łucja  '), 'Ł');
    expect(ZzProfileHeader.initials('Jan Maria Rokita'), 'JR');
    expect(ZzProfileHeader.initials(''), '?');
  });

  test('powiadomienie: numer zamówienia z danych i opis', () {
    expect(_n('1', 'order.in_delivery', payload: '{"OrderId":"abc"}').orderId, 'abc');
    expect(_n('1', 'order.placed', payload: '{"orderId":"x1","Total":12.5}').orderId, 'x1');
    expect(_n('1', 'customer.welcome', payload: '{"Email":"a@b"}').orderId, isNull);
    expect(_n('1', 'order.ready', payload: 'nie-json').orderId, isNull);
    expect(_n('1', 'order.in_delivery').detail, 'Kierowca jest w drodze.');
    expect(_n('1', 'nieznany').detail, isNull);
  });

  group('konto', () {
    testWidgets('nagłówek, sekcje, licznik nieprzeczytanych, wygląd', (tester) async {
      final d = _Deps()..notifs.items = [_n('1', 'order.placed'), _n('2', 'order.ready'), _n('3', 'x', read: true)];
      await _pump(tester, '/account', deps: d, size: const Size(390, 844));
      expect(find.text('AN'), findsOneWidget);
      expect(find.text('Anna Nowak'), findsOneWidget);
      for (final s in ['Zakupy', 'Konto', 'Pomoc', 'Wygląd']) {
        expect(find.text(s), findsWidgets, reason: s);
      }
      expect(find.text('2'), findsOneWidget, reason: 'licznik przy Powiadomieniach');
      final row = tester.getSemantics(find.widgetWithText(ZzMenuRow, 'Powiadomienia'));
      expect(row.label, contains('nowe: 2'));
      await tester.scrollUntilVisible(find.text('Ciemny'), 200);
      await tester.tap(find.text('Ciemny'));
      await tester.pump();
      expect(
        ProviderScope.containerOf(tester.element(find.byType(AccountScreen))).read(themeModeProvider),
        ThemeMode.dark,
      );
    });

    testWidgets('„Moje adresy" otwiera listę adresów', (tester) async {
      await _pump(tester, '/account', size: const Size(390, 844));
      await tester.tap(find.text('Moje adresy'));
      await tester.pumpAndSettle();
      expect(find.text('Brak zapisanych adresów'), findsOneWidget);
    });

    testWidgets('360 × 600, tekst 130 %: bez przepełnień', (tester) async {
      await _pump(tester, '/account', textScale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Wyloguj się'), findsOneWidget);
    });
  });

  group('adresy', () {
    testWidgets('pusty stan → formularz; reguły bez zmian, błędy w formularzu; zapis odświeża listę', (tester) async {
      final d = await _pump(tester, '/addresses', size: const Size(390, 844));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dodaj adres'));
      await tester.pumpAndSettle();
      expect(find.text('Nowy adres'), findsOneWidget);
      Future<void> save() async {
        await tester.ensureVisible(find.text('Zapisz adres'));
        await tester.tap(find.text('Zapisz adres'));
        await tester.pumpAndSettle();
      }

      await save();
      expect(find.text('Podaj ulicę, numer domu i miasto.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Ulica'), 'Raba Wyżna');
      await tester.enterText(find.widgetWithText(TextField, 'Nr domu'), '12');
      await tester.enterText(find.widgetWithText(TextField, 'Miasto'), 'Raba Wyżna');
      await tester.enterText(find.widgetWithText(TextField, 'Kod pocztowy'), '3472');
      await save();
      expect(find.text('Podaj poprawny kod pocztowy (XX-XXX).'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Kod pocztowy'), '34-721');
      await save();
      expect(d.ordering.saved.single.$1['postalCode'], '34-721');
      expect(d.ordering.saved.single.$1['apartmentNo'], isNull);
      expect(find.text('Nowy adres'), findsNothing, reason: 'arkusz zamknięty');
      expect(find.byType(ZzAddressCard), findsOneWidget);
    });

    testWidgets('błąd zapisu z serwera w formularzu, arkusz zostaje', (tester) async {
      final d = _Deps()
        ..ordering.addresses = [_addr('a1', def: true)]
        ..ordering.failSave = ApiException(code: 'x', message: 'Adres poza strefą dostaw.', statusCode: 400);
      await _pump(tester, '/addresses', deps: d, size: const Size(390, 844));
      await tester.tap(find.text('Edytuj'));
      await tester.pumpAndSettle();
      expect(find.text('Edytuj adres'), findsOneWidget);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Kod pocztowy')).controller!.text, '34-721');
      await tester.ensureVisible(find.text('Zapisz adres'));
      await tester.tap(find.text('Zapisz adres'));
      await tester.pumpAndSettle();
      expect(find.text('Adres poza strefą dostaw.'), findsOneWidget);
      expect(find.text('Edytuj adres'), findsOneWidget);
    });

    testWidgets('domyślny na górze; usuwanie z potwierdzeniem (Anuluj nic nie usuwa)', (tester) async {
      final d = _Deps()..ordering.addresses = [_addr('a2', label: 'Praca'), _addr('a1', def: true)];
      await _pump(tester, '/addresses', deps: d, size: const Size(390, 844));
      final cards = tester.widgetList<ZzAddressCard>(find.byType(ZzAddressCard)).toList();
      expect(cards.first.address.id, 'a1');
      expect(find.text('Domyślny'), findsOneWidget);
      expect(find.text('Uwagi: Brama od podwórza'), findsOneWidget);

      await tester.tap(find.text('Usuń').last);
      await tester.pumpAndSettle();
      expect(find.text('Usunąć adres?'), findsOneWidget);
      await tester.tap(find.text('Anuluj'));
      await tester.pumpAndSettle();
      expect(d.ordering.deleted, isEmpty);

      await tester.tap(find.text('Usuń').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Usuń').last);
      await tester.pumpAndSettle();
      expect(d.ordering.deleted, ['a2']);
      expect(find.byType(ZzAddressCard), findsOneWidget);
    });

    testWidgets('nieudane „Ustaw domyślny" — komunikat zamiast cichego błędu', (tester) async {
      final d = _Deps()
        ..ordering.addresses = [_addr('a1', def: true), _addr('a2', label: 'Praca')]
        ..ordering.failDefault = ApiException(code: 'network', message: '');
      await _pump(tester, '/addresses', deps: d, size: const Size(390, 844));
      await tester.tap(find.text('Ustaw domyślny'));
      await tester.pumpAndSettle();
      expect(find.text('Nie udało się ustawić adresu domyślnego.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('360 × 600, tekst 130 %: lista i formularz bez przepełnień', (tester) async {
      final d = _Deps()..ordering.addresses = [_addr('a1', def: true), _addr('a2', label: 'Działka nad jeziorem')];
      await _pump(tester, '/addresses', deps: d, textScale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Dodaj adres'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('powiadomienia', () {
    testWidgets('sekcje, opis; dotknięcie: przeczytane + zamówienie; licznik odświeżony', (tester) async {
      final d = _Deps()
        ..notifs.items = [
          _n('1', 'order.in_delivery', payload: '{"OrderId":"ord-7"}'),
          _n('2', 'customer.welcome', read: true),
        ];
      await _pump(tester, '/start', deps: d, size: const Size(390, 844));
      await _pushFrom(tester, '/notifications');
      expect(find.text('Nowe'), findsOneWidget);
      expect(find.text('Wcześniejsze'), findsOneWidget);
      expect(find.text('Kierowca jest w drodze.'), findsOneWidget);
      final card = tester.getSemantics(find.widgetWithText(ZzNotificationCard, 'Zamówienie w dostawie'));
      expect(card.label, startsWith('Nowe, Zamówienie w dostawie'));
      await tester.tap(find.text('Zamówienie w dostawie'));
      await tester.pumpAndSettle();
      expect(d.notifs.marked, ['1']);
      expect(find.text('ZAMÓWIENIE ord-7'), findsOneWidget);
      // Przeczytane powitanie bez zamówienia nie jest aktywne.
      GoRouter.of(tester.element(find.text('ZAMÓWIENIE ord-7'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Nowe'), findsNothing, reason: 'lista odświeżona po oznaczeniu');
      expect(
        tester.widget<ZzNotificationCard>(find.widgetWithText(ZzNotificationCard, 'Witaj w Dowózka.pl')).onTap,
        isNull,
      );
    });

    testWidgets('pusty stan', (tester) async {
      await _pump(tester, '/notifications');
      expect(find.text('Brak powiadomień'), findsOneWidget);
    });

    testWidgets('błąd: zrozumiały komunikat bez tekstu wyjątku', (tester) async {
      final d = _Deps()..notifs.fail = StateError('boom');
      await _pump(tester, '/notifications', deps: d);
      expect(find.textContaining('Nie udało się wczytać powiadomień'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
    });

    testWidgets('360 × 600, tekst 130 %: bez przepełnień', (tester) async {
      final d = _Deps()
        ..notifs.items = [
          for (final t in ['order.placed', 'payment.authorized', 'order.ready', 'order.delivered']) _n(t, t),
        ];
      await _pump(tester, '/notifications', deps: d, textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });

  group('formularze', () {
    testWidgets('zgłoś uwagę: rodzaj z przełącznika, błąd pod przyciskiem', (tester) async {
      final d = await _pump(tester, '/start', size: const Size(390, 844));
      await _pushFrom(tester, '/feedback');
      await tester.tap(find.text('Wyślij uwagę'));
      await tester.pump();
      expect(find.text('Napisz, co chcesz zgłosić.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('Błąd'));
      await tester.enterText(find.widgetWithText(TextField, 'Treść uwagi'), 'Nie działa filtr');
      await tester.tap(find.text('Wyślij uwagę'));
      await tester.pumpAndSettle();
      expect(d.feedback.sent, ['Bug: Nie działa filtr']);
      expect(find.text('START'), findsOneWidget);
    });

    testWidgets('zmiana hasła: reguły bez zmian, błędy pod przyciskiem, błąd serwera', (tester) async {
      final d = await _pump(tester, '/start', size: const Size(390, 844));
      d.auth.fail = ApiException(code: 'x', message: 'Obecne hasło jest nieprawidłowe.', statusCode: 400);
      await _pushFrom(tester, '/change-password');
      Future<void> submit() async {
        await tester.tap(find.text('Zapisz nowe hasło'));
        await tester.pumpAndSettle();
      }

      await submit();
      expect(find.text('Podaj obecne i nowe hasło.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Obecne hasło'), 'stare1');
      await tester.enterText(find.widgetWithText(TextField, 'Nowe hasło'), '12345');
      await submit();
      expect(find.text('Nowe hasło musi mieć co najmniej 6 znaków.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Nowe hasło'), '123456');
      await tester.enterText(find.widgetWithText(TextField, 'Powtórz nowe hasło'), '1234567');
      await submit();
      expect(find.text('Hasła nie są takie same.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Powtórz nowe hasło'), '123456');
      await submit();
      expect(find.text('Obecne hasło jest nieprawidłowe.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
