import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/widgets/zz_logo.dart';

/// Ekran startowy (E3-8): maskotka wjeżdża z lewej, potem pojawia się logo (łącznie 900 ms, limit 1 200 ms).
/// Widoczny tylko na czas przywracania sesji — animacja niczego nie opóźnia: gdy dane są gotowe (np. wejście
/// z kodu QR), aplikacja przechodzi dalej od razu. „Ogranicz ruch": od razu stan końcowy.
/// Wskaźnik ładowania pokazuje się dopiero po chwili, a przy długim łączeniu (uśpiony serwer) — dopisek.
class SplashScreen extends ConsumerStatefulWidget {
  /// Po ilu sekundach pokazać wskaźnik i dopisek o wolnym łączeniu (testy skracają).
  final Duration spinnerAfter;
  final Duration slowAfter;

  const SplashScreen({
    super.key,
    this.spinnerAfter = const Duration(milliseconds: 900),
    this.slowAfter = const Duration(seconds: 6),
  });

  static const intro = Duration(milliseconds: 900);

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: SplashScreen.intro);
  late final Animation<double> _mascot = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, 0.6, curve: ZzMotion.enter),
  );
  late final Animation<double> _logo = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.4, 1, curve: ZzMotion.enter),
  );
  Timer? _spinnerTimer;
  Timer? _slowTimer;
  bool _showSpinner = false;
  bool _slow = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authControllerProvider.notifier).bootstrap();
    });
    _spinnerTimer = Timer(widget.spinnerAfter, () {
      if (mounted) setState(() => _showSpinner = true);
    });
    _slowTimer = Timer(widget.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ZzMotion.reduced(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _spinnerTimer?.cancel();
    _slowTimer?.cancel();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Scaffold(
      backgroundColor: p.card,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(ZzSpace.screen),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FadeTransition(
                opacity: _mascot,
                child: SlideTransition(
                  position: Tween(begin: const Offset(-0.35, 0), end: Offset.zero).animate(_mascot),
                  child: SvgPicture.asset(
                    'assets/svg/illustrations/mascot.svg',
                    height: 132,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              const SizedBox(height: ZzSpace.lg),
              FadeTransition(
                opacity: _logo,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(_logo),
                  child: Semantics(
                    label: 'Dowózka.pl',
                    child: const ExcludeSemantics(child: ZzLogo(height: 42)),
                  ),
                ),
              ),
              const SizedBox(height: ZzSpace.xl),
              // Miejsce na wskaźnik jest zarezerwowane od początku — jego pojawienie się nie przesuwa logo.
              Column(
                children: [
                  AnimatedOpacity(
                    opacity: _showSpinner ? 1 : 0,
                    duration: ZzMotion.of(context, ZzMotion.base),
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 3, color: p.brandStrong),
                    ),
                  ),
                  const SizedBox(height: ZzSpace.md),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _slow ? 'Łączymy się z serwerem — to może chwilę potrwać.' : '',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
