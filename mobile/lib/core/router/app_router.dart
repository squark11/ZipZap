import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_state.dart';
import '../navigation/last_store.dart';
import '../providers.dart';
import 'main_scaffold.dart';
import 'not_found_screen.dart';
import 'redirects.dart';
import '../../features/account/login_screen.dart';
import '../../features/account/forgot_password_screen.dart';
import '../../features/account/change_password_screen.dart';
import '../../features/account/addresses_screen.dart';
import '../../features/account/account_screen.dart';
import '../../features/cart/cart_screen.dart';
import '../../features/catalog/store_detail_screen.dart';
import '../../features/checkout/checkout_screen.dart';
import '../../features/feedback/feedback_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/orders/my_orders_screen.dart';
import '../../features/orders/order_track_screen.dart';
import '../../features/payment/payment_screen.dart';
import '../../features/splash/splash_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/onboarding/onboarding_state.dart';
import '../../features/home/home_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/dev/ui_gallery_screen.dart';
import '../theme/zz_theme.dart';
import '../ui/zz_layout.dart';

bool _needsAuth(String loc) =>
    loc.startsWith('/checkout') ||
    loc.startsWith('/pay') ||
    loc.startsWith('/orders') ||
    loc.startsWith('/account') ||
    loc.startsWith('/notifications');

/// Parametr źródła w stałym linku do sklepu (np. kod QR: `/s/{slug}?src=qr`) — tylko do pomiaru wejść.
const sourceParam = 'src';

/// Karta sklepu: `/s/{slug}` (stały link z kodu QR) albo `/stores/{id}` (z listy). Zwraca slug/id albo null.
String? _storeRefOf(String path) {
  final m = RegExp(r'^/(?:s|stores)/([^/]+)$').firstMatch(path);
  return m == null ? null : Uri.decodeComponent(m.group(1)!);
}

/// Zmiana zakładki (E3-9, spec. ruchu): przenikanie 120 ms, bez przesuwania całych ekranów; „ogranicz ruch" — od razu.
Page<void> _tabPage(BuildContext context, GoRouterState state, Widget child) {
  final d = ZzMotion.of(context, ZzMotion.fast);
  if (d == Duration.zero) return NoTransitionPage(key: state.pageKey, child: child);
  return CustomTransitionPage(
    key: state.pageKey,
    child: child,
    transitionDuration: d,
    reverseTransitionDuration: d,
    transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  // Plansze powitalne: przeliczenie tras tylko po odczycie z magazynu (nieznane → znane), nie po oznaczeniu.
  ref.listen(onboardingProvider, (prev, next) {
    if (prev == null && next != null) refresh.value++;
  });
  ref.onDispose(refresh.dispose);
  // Wczytaj zapamiętany sklep już przy starcie (z magazynu), żeby był gotowy, zanim klient się zaloguje.
  ref.read(lastStoreProvider);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, gstate) {
      final auth = ref.read(authControllerProvider);
      final onboardingSeen = ref.read(onboardingProvider);
      final loc = gstate.matchedLocation;
      final uri = gstate.uri;

      // Podczas bootstrapu (sesja i stan plansz powitalnych) pokazujemy splash, ale zapamiętujemy dokąd
      // użytkownik zmierzał (deep‑link do sklepu / z powiadomienia / z kodu QR).
      if (auth.status == AuthStatus.unknown || onboardingSeen == null) {
        if (loc == '/splash') return null;
        return '/splash?from=${Uri.encodeComponent(uri.toString())}';
      }
      // Po bootstrapie wracamy na zapamiętaną trasę (lub domyślnie /stores).
      if (loc == '/splash') {
        String? target;
        final from = uri.queryParameters['from'];
        if (from != null && from.isNotEmpty) {
          final decoded = Uri.decodeComponent(from);
          if (decoded.startsWith('/') && !decoded.startsWith('//') && !decoded.startsWith('/splash')) {
            target = decoded;
          }
        }
        // Plansze powitalne (E3-8) tylko przy pierwszym zwykłym uruchomieniu (adres „/", ikona aplikacji).
        // Wejście z linku/kodu QR/powiadomienia albo zalogowany klient: od razu do celu, plansze już się nie pokażą.
        final plainStart = target == null || target == '/';
        if (!onboardingSeen) {
          if (plainStart && !auth.isAuthenticated) return '/onboarding';
          // Po zakończeniu przekierowania — nie zmieniamy stanu dostawcy w trakcie budowania drzewa.
          scheduleMicrotask(() => ref.read(onboardingProvider.notifier).markSeen());
        }
        return target ?? '/stores';
      }
      // Po obejrzeniu plansz („Wstecz" w przeglądarce, stary link) — strona główna.
      if (loc == '/onboarding' && onboardingSeen) return '/stores';

      // Wejście z kodu QR/kampanii: zliczamy źródło (raz na sesję) i czyścimy adres — odświeżenie strony, zakładka
      // czy udostępniony dalej link nie liczą się ponownie jako skan. Źródło niczego nie odblokowuje.
      final src = uri.queryParameters[sourceParam];
      if (src != null) {
        final storeRef = _storeRefOf(uri.path);
        if (storeRef != null) ref.read(storeEntryRecorderProvider).record(storeRef, src);
        final rest = Map<String, String>.of(uri.queryParameters)..remove(sourceParam);
        return rest.isEmpty ? uri.path : Uri(path: uri.path, queryParameters: rest).toString();
      }

      if (_needsAuth(loc) && !auth.isAuthenticated) {
        return '/login?redirect=${Uri.encodeComponent(uri.toString())}';
      }
      if (loc == '/login' && auth.isAuthenticated) {
        return safeInternalRedirect(uri.queryParameters['redirect']) ?? ref.read(lastStoreProvider)?.path ?? '/stores';
      }
      return null;
    },
    errorBuilder: (_, _) => const NotFoundScreen(),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => '/stores'),
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),

      // Główne zakładki z dolną nawigacją.
      ShellRoute(
        builder: (context, state, child) => MainScaffold(child: child),
        routes: [
          GoRoute(path: '/stores', pageBuilder: (c, s) => _tabPage(c, s, const HomeScreen())),
          GoRoute(path: '/search', pageBuilder: (c, s) => _tabPage(c, s, const SearchScreen())),
          GoRoute(path: '/cart', pageBuilder: (c, s) => _tabPage(c, s, const CartScreen())),
          GoRoute(path: '/orders', pageBuilder: (c, s) => _tabPage(c, s, const MyOrdersScreen())),
          GoRoute(path: '/account', pageBuilder: (c, s) => _tabPage(c, s, const AccountScreen())),
        ],
      ),

      // Ekrany pełnoekranowe (bez dolnej nawigacji).
      // Stały link do oferty sklepu — ten adres jest w kodach QR (`/s/{slug}?src=qr`).
      GoRoute(
        path: '/s/:slug',
        builder: (_, s) => ZzPage(maxWidth: 840, child: StoreDetailScreen(storeRef: s.pathParameters['slug']!)),
      ),
      GoRoute(
        path: '/stores/:id',
        builder: (_, s) => ZzPage(maxWidth: 840, child: StoreDetailScreen(storeRef: s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/checkout',
        builder: (_, _) => const ZzPage(child: CheckoutScreen()),
      ),
      GoRoute(
        path: '/pay/:orderId',
        builder: (_, s) => ZzPage(child: PaymentScreen(orderId: s.pathParameters['orderId']!)),
      ),
      GoRoute(
        path: '/orders/:id',
        // `extra: orderJustPlaced` — prosto po złożeniu zamówienia (znak sukcesu); odświeżenie strony go nie powtarza.
        builder: (_, s) => ZzPage(
          child: OrderTrackScreen(orderId: s.pathParameters['id']!, justPlaced: s.extra == orderJustPlaced),
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const ZzPage(child: NotificationsScreen()),
      ),
      GoRoute(
        path: '/feedback',
        builder: (_, state) => ZzPage(child: FeedbackScreen(screen: state.uri.queryParameters['from'])),
      ),
      GoRoute(
        path: '/login',
        // Szeroko: panel z ilustracją + formularz (E3-6).
        builder: (_, s) => ZzPage(maxWidth: 1040, child: LoginScreen(redirect: s.uri.queryParameters['redirect'])),
      ),
      GoRoute(
        path: '/forgot-password',
        // E-mail wpisany na ekranie logowania (przekazany w pamięci, nie w adresie).
        builder: (_, s) => ZzPage(
          maxWidth: 1040,
          child: ForgotPasswordScreen(initialEmail: s.extra is String ? s.extra as String : null),
        ),
      ),
      GoRoute(
        path: '/change-password',
        builder: (_, _) => const ZzPage(child: ChangePasswordScreen()),
      ),
      GoRoute(
        path: '/addresses',
        builder: (_, _) => const ZzPage(child: AddressesScreen()),
      ),
      // Galeria komponentów Design Systemu — tylko w trybie deweloperskim (kDebugMode), nie w wersji produkcyjnej.
      if (kDebugMode) GoRoute(path: '/dev/ui', builder: (_, _) => const UiGalleryScreen()),
    ],
  );
});
