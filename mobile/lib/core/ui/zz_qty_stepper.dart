import 'package:flutter/material.dart';

import '../theme/zz_theme.dart';

/// Licznik ilości `− n +` (pigułka na tle marki jasnej). Pola dotyku 48 × 48 px, etykiety dla czytnika ekranu,
/// cyfra przesuwa się w górę (więcej) albo w dół (mniej) w 120 ms (E3-9; bez animacji przy „ogranicz ruch").
class ZzQtyStepper extends StatelessWidget {
  final int quantity;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  /// Nazwa produktu do etykiet dostępności („Mniej: Jabłka").
  final String itemLabel;

  /// Tekst ilości (np. „2 kg"); domyślnie sama liczba.
  final String? valueText;

  /// Dotknięcie liczby (np. wpisanie ilości z klawiatury w koszyku). Gdy null — liczba nie jest przyciskiem.
  final VoidCallback? onValueTap;

  const ZzQtyStepper({
    super.key,
    required this.quantity,
    required this.onMinus,
    required this.onPlus,
    required this.itemLabel,
    this.valueText,
    this.onValueTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    Widget btn(IconData icon, VoidCallback? onTap, String label) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: zzMinTouch,
          height: zzMinTouch,
          child: Icon(icon, size: 20, color: onTap == null ? p.textMuted : p.brandStrong),
        ),
      ),
    );
    Widget value() {
      final text = ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 24),
        child: _RollingValue(
          quantity: quantity,
          child: Text(
            valueText ?? '$quantity',
            key: ValueKey(valueText ?? quantity),
            textAlign: TextAlign.center,
            semanticsLabel: 'Ilość: ${valueText ?? quantity}',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.text),
          ),
        ),
      );
      if (onValueTap == null) return text;
      return Semantics(
        button: true,
        hint: 'Wpisz ilość',
        child: InkWell(
          onTap: onValueTap,
          borderRadius: BorderRadius.circular(ZzRadius.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: zzMinTouch, minHeight: zzMinTouch),
            child: Center(widthFactor: 1, child: text),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(color: p.brandTint, borderRadius: BorderRadius.circular(ZzRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove, onMinus, 'Mniej: $itemLabel'),
          value(),
          btn(Icons.add, onPlus, 'Więcej: $itemLabel'),
        ],
      ),
    );
  }
}

/// Cyfra licznika: nowa wjeżdża od dołu przy zwiększeniu, od góry przy zmniejszeniu; stara wyjeżdża w przeciwną stronę.
class _RollingValue extends StatefulWidget {
  final int quantity;
  final Widget child; // z kluczem zależnym od wartości
  const _RollingValue({required this.quantity, required this.child});

  @override
  State<_RollingValue> createState() => _RollingValueState();
}

class _RollingValueState extends State<_RollingValue> {
  bool _up = true;

  @override
  void didUpdateWidget(_RollingValue old) {
    super.didUpdateWidget(old);
    if (widget.quantity != old.quantity) _up = widget.quantity > old.quantity;
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.child.key;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: ZzMotion.of(context, ZzMotion.fast),
        switchInCurve: ZzMotion.enter,
        switchOutCurve: ZzMotion.exit,
        transitionBuilder: (child, anim) {
          final incoming = child.key == current;
          final dy = _up ? 0.7 : -0.7;
          return SlideTransition(
            position: Tween(begin: Offset(0, incoming ? dy : -dy), end: Offset.zero).animate(anim),
            child: FadeTransition(opacity: anim, child: child),
          );
        },
        child: widget.child,
      ),
    );
  }
}
