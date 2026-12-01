import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/zz_theme.dart';

/// Klasa szerokości okna wg [ZzBreakpoints].
enum ZzWidth { compact, medium, expanded, large }

extension ZzWidthX on BuildContext {
  ZzWidth get zzWidth {
    final w = MediaQuery.sizeOf(this).width;
    if (w >= ZzBreakpoints.large) return ZzWidth.large;
    if (w >= ZzBreakpoints.expanded) return ZzWidth.expanded;
    if (w >= ZzBreakpoints.medium) return ZzWidth.medium;
    return ZzWidth.compact;
  }

  /// Od 900 px: nawigacja boczna zamiast dolnej.
  bool get zzSideNav => MediaQuery.sizeOf(this).width >= ZzBreakpoints.expanded;
}

/// Wyśrodkowana kolumna treści o ograniczonej szerokości — na tablecie i komputerze listy i formularze nie
/// rozciągają się na cały ekran (design-system.md §7). Tło poza kolumną = tło ekranu.
class ZzPage extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const ZzPage({super.key, required this.child, this.maxWidth = ZzBreakpoints.singleColumn});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.zz.surface,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    ),
  );
}

/// Lewy przycisk paska ekranu pełnoekranowego: „wstecz", gdy jest dokąd wrócić; w przeciwnym razie „zamknij" →
/// [fallback]. Ekran otwarty z linku, po odświeżeniu strony albo przez przekierowanie (np. logowanie przed
/// „Zamówieniami") nie ma nic pod spodem — bez tego klient nie miał jak z niego wyjść.
class ZzBackOrClose extends StatelessWidget {
  final String fallback;
  const ZzBackOrClose({super.key, this.fallback = '/stores'});

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null || router.canPop()) return const BackButton();
    return IconButton(icon: const Icon(Icons.close), tooltip: 'Zamknij', onPressed: () => context.go(fallback));
  }
}
