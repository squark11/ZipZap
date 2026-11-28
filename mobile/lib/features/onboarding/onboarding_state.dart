import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// Czy klient widział już plansze powitalne (E3-8). `null` — jeszcze nie wiadomo (trwa odczyt z magazynu);
/// do tego czasu aplikacja zostaje na ekranie startowym, żeby nie mignęła plansza ani strona główna.
///
/// Trwałe (magazyn aplikacji): plansze pokazujemy raz na urządzeniu/przeglądarce. Gdy magazyn nie działa
/// (np. tryb prywatny), plansze mogą pojawić się ponownie — można je pominąć jednym dotknięciem.
class OnboardingController extends Notifier<bool?> {
  static const storageKey = 'zz_onboarding_seen';

  @override
  bool? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    final raw = await ref.read(appStorageProvider).read(storageKey);
    if (state != null) return; // markSeen() zdążył wcześniej
    state = raw == '1';
  }

  /// Plansze obejrzane, pominięte albo zbędne (wejście z linku/QR, zalogowany klient) — więcej się nie pokażą.
  Future<void> markSeen() async {
    if (state == true) return;
    state = true;
    await ref.read(appStorageProvider).write(storageKey, '1');
  }
}

final onboardingProvider = NotifierProvider<OnboardingController, bool?>(OnboardingController.new);
