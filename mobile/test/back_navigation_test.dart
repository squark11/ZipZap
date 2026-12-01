// Ekrany pełnoekranowe otwarte bez niczego pod spodem (link, odświeżenie, przekierowanie do logowania) muszą mieć
// wyjście: „Zamknij" prowadzi do wskazanego miejsca; otwarte nad innym ekranem — zwykła strzałka „wstecz".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zipzap/core/theme/zz_theme.dart';
import 'package:zipzap/core/ui/ui.dart';

GoRouter _router(String initial) => GoRouter(
  initialLocation: initial,
  routes: [
    GoRoute(
      path: '/stores',
      builder: (c, _) => Scaffold(
        body: TextButton(onPressed: () => c.push('/login'), child: const Text('START')),
      ),
    ),
    GoRoute(
      path: '/account',
      builder: (_, _) => const Scaffold(body: Text('KONTO')),
    ),
    GoRoute(
      path: '/login',
      builder: (_, _) => Scaffold(
        appBar: AppBar(leading: const ZzBackOrClose(), title: const Text('Logowanie')),
      ),
    ),
    GoRoute(
      path: '/addresses',
      builder: (_, _) => Scaffold(
        appBar: AppBar(
          leading: const ZzBackOrClose(fallback: '/account'),
          title: const Text('Moje adresy'),
        ),
      ),
    ),
  ],
);

Future<GoRouter> _pump(WidgetTester tester, String initial) async {
  final r = _router(initial);
  await tester.pumpWidget(MaterialApp.router(theme: ZzTheme.light(), routerConfig: r));
  await tester.pumpAndSettle();
  return r;
}

void main() {
  testWidgets('logowanie otwarte bezpośrednio: „Zamknij" prowadzi na Start', (tester) async {
    final r = await _pump(tester, '/login');
    expect(find.byType(BackButton), findsNothing);
    await tester.tap(find.byTooltip('Zamknij'));
    await tester.pumpAndSettle();
    expect(r.routerDelegate.currentConfiguration.uri.path, '/stores');
  });

  testWidgets('logowanie otwarte nad Startem: strzałka „wstecz" wraca', (tester) async {
    await _pump(tester, '/stores');
    await tester.tap(find.text('START'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Zamknij'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('START'), findsOneWidget);
  });

  testWidgets('adresy po odświeżeniu strony: „Zamknij" prowadzi do Konta', (tester) async {
    final r = await _pump(tester, '/addresses');
    await tester.tap(find.byTooltip('Zamknij'));
    await tester.pumpAndSettle();
    expect(r.routerDelegate.currentConfiguration.uri.path, '/account');
  });
}
