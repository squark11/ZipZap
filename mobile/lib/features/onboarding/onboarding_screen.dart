import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/zz_theme.dart';
import 'onboarding_state.dart';

/// Jedna plansza powitalna: ilustracja, nagłówek, krótki opis.
class OnboardingBoard {
  final String art;
  final String title;
  final String body;
  const OnboardingBoard(this.art, this.title, this.body);
}

/// Treść plansz — bez obietnic, których sklep nie składa (godziny, ceny, czasy dostawy zależą od sklepu).
const onboardingBoards = [
  OnboardingBoard(
    'assets/svg/illustrations/onboarding_1_sklepy.svg',
    'Lokalne sklepy z Twojej okolicy',
    'Wybierz sklep i dodaj produkty do koszyka — tak jak na zwykłych zakupach.',
  ),
  OnboardingBoard(
    'assets/svg/illustrations/onboarding_2_rundy.svg',
    'Zakupy robimy o stałych godzinach',
    'Przy zamówieniu wybierasz termin dostawy, a sklep kompletuje zakupy przed wyjazdem kierowcy.',
  ),
  OnboardingBoard(
    'assets/svg/illustrations/onboarding_3_dostawa.svg',
    'Dostawa pod same drzwi',
    'Status zamówienia śledzisz w aplikacji — od przyjęcia aż do dostawy.',
  ),
];

/// Plansze powitalne (E3-8): trzy plansze przy pierwszym uruchomieniu, „Pomiń" na każdej poza ostatnią.
/// Przesuwanie palcem (i myszą na komputerze) albo „Dalej"; „ogranicz ruch" — zmiana planszy bez animacji.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  bool get _last => _page == onboardingBoards.length - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) return _finish();
    final to = _page + 1;
    if (ZzMotion.reduced(context)) {
      _pages.jumpToPage(to);
    } else {
      _pages.animateToPage(to, duration: ZzMotion.slow, curve: ZzMotion.enter);
    }
  }

  void _finish() {
    unawaited(ref.read(onboardingProvider.notifier).markSeen());
    context.go('/stores');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Scaffold(
      backgroundColor: p.surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, ZzSpace.xs, ZzSpace.sm, 0),
                    child: Visibility(
                      visible: !_last,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: TextButton(onPressed: _finish, child: const Text('Pomiń')),
                    ),
                  ),
                ),
                Expanded(
                  child: ScrollConfiguration(
                    // Komputer: plansze da się też przeciągnąć myszą.
                    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: onboardingBoards.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (_, i) => _Board(onboardingBoards[i]),
                    ),
                  ),
                ),
                const SizedBox(height: ZzSpace.md),
                _Dots(count: onboardingBoards.length, index: _page),
                const SizedBox(height: ZzSpace.lg),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: ZzSpace.screen),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(onPressed: _next, child: Text(_last ? 'Zaczynamy' : 'Dalej')),
                  ),
                ),
                const SizedBox(height: ZzSpace.lg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Board extends StatelessWidget {
  final OnboardingBoard board;
  const _Board(this.board);

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, c) {
        // Ilustracja dzieli miejsce z tekstem; na bardzo niskim ekranie (albo przy dużym tekście) znika,
        // a tekst w razie potrzeby się przewija — nic nie jest ucinane.
        final artHeight = math.min(240.0, c.maxHeight * 0.55);
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: ZzSpace.screen),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (artHeight >= 96) ...[
                  SvgPicture.asset(board.art, height: artHeight, excludeFromSemantics: true),
                  const SizedBox(height: ZzSpace.xl),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    board.title,
                    textAlign: TextAlign.center,
                    style: t.headlineSmall?.copyWith(color: p.heading, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: ZzSpace.sm),
                Text(
                  board.body,
                  textAlign: TextAlign.center,
                  style: t.bodyLarge?.copyWith(color: p.textMuted, height: 1.45),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Kropki postępu; czytnik ekranu słyszy „Plansza N z M" przy każdej zmianie.
class _Dots extends StatelessWidget {
  final int count;
  final int index;
  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final d = ZzMotion.of(context, ZzMotion.base);
    return Semantics(
      liveRegion: true,
      label: 'Plansza ${index + 1} z $count',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: d,
                curve: ZzMotion.enter,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == index ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == index ? p.brandStrong : p.textMuted.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
