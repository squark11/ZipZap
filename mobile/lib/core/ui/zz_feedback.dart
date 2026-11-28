import 'package:flutter/material.dart';

import '../theme/zz_theme.dart';

/// Rodzaj krótkiego komunikatu na dole ekranu.
enum ZzMessageKind { info, success, error }

/// Jednolity krótki komunikat (E3-9): ten sam wygląd, ikona rodzaju i czas na każdym ekranie.
/// Nowy komunikat zastępuje poprzedni (bez kolejki kilku pasków). Błąd wisi dłużej (6 s), żeby zdążyć przeczytać.
void showZzMessage(BuildContext context, String text, {ZzMessageKind kind = ZzMessageKind.info}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger != null) zzMessageOn(messenger, text, kind: kind);
}

/// Jak [showZzMessage], gdy kontekst może już nie istnieć (komunikat po `await`) — z zapamiętanego [messenger].
void zzMessageOn(ScaffoldMessengerState messenger, String text, {ZzMessageKind kind = ZzMessageKind.info}) {
  final icon = switch (kind) {
    ZzMessageKind.info => Icons.info_outline,
    ZzMessageKind.success => Icons.check_circle_outline,
    ZzMessageKind.error => Icons.error_outline,
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: ValueKey('zz-message-${kind.name}'),
        duration: Duration(seconds: kind == ZzMessageKind.error ? 6 : 4),
        content: Row(
          children: [
            Icon(icon, color: ZzColors.onGraphiteMuted, size: 20), // tło paska: grafit w obu motywach
            const SizedBox(width: ZzSpace.md),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
}

/// Podskok (E3-9, spec. ruchu): przy wzroście [value] zawartość skaluje się 1 → 1,2 → 1 (200 + 250 ms).
/// Np. plakietka koszyka po dodaniu produktu. „Ogranicz ruch" — bez animacji.
class ZzBump extends StatefulWidget {
  final int value;
  final Widget child;
  const ZzBump({super.key, required this.value, required this.child});

  static const up = Duration(milliseconds: 200);
  static const down = Duration(milliseconds: 250);

  @override
  State<ZzBump> createState() => _ZzBumpState();
}

class _ZzBumpState extends State<ZzBump> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: ZzBump.up + ZzBump.down);
  late final Animation<double> _scale = TweenSequence([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.2).chain(CurveTween(curve: ZzMotion.enter)),
      weight: ZzBump.up.inMilliseconds.toDouble(),
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.2, end: 1.0).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: ZzBump.down.inMilliseconds.toDouble(),
    ),
  ]).animate(_c);

  @override
  void didUpdateWidget(ZzBump old) {
    super.didUpdateWidget(old);
    if (widget.value > old.value && !ZzMotion.reduced(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}

/// Plakietka liczby w koszyku — jedna w całej aplikacji (dolna nawigacja, nawigacja boczna, pasek sklepu);
/// podskakuje po dodaniu produktu. Kolor akcentu w obu motywach (stały kontrast z grafitową cyfrą).
class ZzCartBadge extends StatelessWidget {
  final int count;
  const ZzCartBadge({super.key, required this.count});

  @override
  Widget build(BuildContext context) => ZzBump(
    value: count,
    child: Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: ZzColors.accent, borderRadius: BorderRadius.circular(ZzRadius.pill)),
      child: Text(
        '$count',
        semanticsLabel: 'w koszyku: $count',
        style: const TextStyle(color: ZzColors.onAccent, fontSize: 11, fontWeight: FontWeight.w700, height: 1.2),
      ),
    ),
  );
}

/// Znak sukcesu (E3-9, spec. ruchu „zamówienie przyjęte"): koło skaluje się (120 ms), potem „✓" rysuje się kreską
/// (130 ms). Nie blokuje niczego obok. „Ogranicz ruch" — od razu stan końcowy.
class ZzSuccessMark extends StatefulWidget {
  final double size;
  final String semanticsLabel;
  const ZzSuccessMark({super.key, this.size = 88, required this.semanticsLabel});

  static const circle = Duration(milliseconds: 120);
  static const check = Duration(milliseconds: 130);

  @override
  State<ZzSuccessMark> createState() => _ZzSuccessMarkState();
}

class _ZzSuccessMarkState extends State<ZzSuccessMark> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: ZzSuccessMark.circle + ZzSuccessMark.check,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ZzMotion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    const split = 120 / 250;
    final circle = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, split, curve: ZzMotion.enter),
    );
    final check = CurvedAnimation(
      parent: _c,
      curve: const Interval(split, 1, curve: Curves.easeOut),
    );
    return Semantics(
      image: true,
      label: widget.semanticsLabel,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _SuccessPainter(
              circle: circle.value,
              check: check.value,
              fill: p.success,
              tint: p.successTint,
              // Kontrast znaku na kole w obu motywach (jasne koło w ciemnym motywie, ciemne w jasnym).
              mark: p.card,
            ),
          ),
        ),
      ),
    );
  }
}

class _SuccessPainter extends CustomPainter {
  final double circle;
  final double check;
  final Color fill;
  final Color tint;
  final Color mark;
  _SuccessPainter({
    required this.circle,
    required this.check,
    required this.fill,
    required this.tint,
    required this.mark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r * circle, Paint()..color = tint);
    canvas.drawCircle(c, r * 0.72 * circle, Paint()..color = fill);
    if (check <= 0) return;
    final s = r * 0.72;
    final path = Path()
      ..moveTo(c.dx - s * 0.42, c.dy + s * 0.02)
      ..lineTo(c.dx - s * 0.12, c.dy + s * 0.32)
      ..lineTo(c.dx + s * 0.45, c.dy - s * 0.3);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * check),
      Paint()
        ..color = mark
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.16
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SuccessPainter old) =>
      old.circle != circle || old.check != check || old.fill != fill || old.mark != mark || old.tint != tint;
}
