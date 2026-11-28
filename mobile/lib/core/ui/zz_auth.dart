import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/zz_theme.dart';
import 'zz_basics.dart';

/// Ilustracja ekranów konta (maskotka-dostawca).
const zzAuthIllustration = 'assets/svg/illustrations/mascot.svg';

/// Od tej szerokości treści — dwie kolumny: panel z ilustracją po lewej, formularz po prawej.
const zzAuthWideFrom = 840.0;

/// Układ ekranów logowania, rejestracji i resetu hasła (E3-6): ilustracja, nagłówek, opis, formularz.
/// Telefon: ilustracja nad formularzem, chowana przy otwartej klawiaturze i na niskim ekranie, gdy [compactArt].
/// Szeroko (≥ [zzAuthWideFrom]): panel marki z ilustracją i krótkimi faktami + formularz o stałej szerokości.
class ZzAuthLayout extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String illustration;

  /// Opis ilustracji dla czytnika ekranu (null = ozdobna, pomijana).
  final String? illustrationLabel;

  /// Element nad nagłówkiem (np. przełącznik Logowanie / Rejestracja).
  final Widget? top;
  final List<Widget> children;

  /// Na niskim ekranie (< 700 px) bez ilustracji i opisu — dłuższy formularz mieści się z przyciskiem.
  final bool compactArt;

  const ZzAuthLayout({
    super.key,
    required this.title,
    this.subtitle,
    this.illustration = zzAuthIllustration,
    this.illustrationLabel,
    this.top,
    required this.children,
    this.compactArt = false,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= zzAuthWideFrom;
        final mq = MediaQuery.of(context);
        // Scaffold zdejmuje wcięcie klawiatury z MediaQuery treści — stan klawiatury czytamy z okna.
        final keyboard = View.of(context).viewInsets.bottom > 0;
        final short = mq.size.height < 700;
        final showArt = !wide && !keyboard && !(compactArt && short);
        final showSubtitle = subtitle != null && !(compactArt && short && !wide);
        final form = ListView(
          padding: EdgeInsets.fromLTRB(ZzSpace.xxl, wide ? ZzSpace.lg : ZzSpace.sm, ZzSpace.xxl, ZzSpace.xxl),
          children: [
            if (showArt) ...[Center(child: _art(height: short ? 88 : 120)), const SizedBox(height: ZzSpace.md)],
            ?top,
            if (top != null) const SizedBox(height: ZzSpace.lg),
            Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.headlineSmall)),
            if (showSubtitle) ...[
              const SizedBox(height: ZzSpace.xs),
              Text(subtitle!, style: TextStyle(color: context.zz.textMuted, height: 1.4)),
            ],
            const SizedBox(height: ZzSpace.xl),
            ...children,
          ],
        );
        if (!wide) return form;
        return Padding(
          padding: const EdgeInsets.all(ZzSpace.xxl),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _BrandPanel(art: _art(height: 220))),
              const SizedBox(width: ZzSpace.xxl),
              SizedBox(width: 420, child: form),
            ],
          ),
        );
      },
    );
  }

  Widget _art({required double height}) {
    final label = illustrationLabel;
    final pic = SvgPicture.asset(illustration, height: height, excludeFromSemantics: label == null);
    return label == null
        ? pic
        : Semantics(
            image: true,
            label: label,
            child: ExcludeSemantics(child: pic),
          );
  }
}

/// Panel marki (szeroki układ): ilustracja + trzy fakty o usłudze (bez obietnic spoza reguł pilotażu).
class _BrandPanel extends StatelessWidget {
  final Widget art;
  const _BrandPanel({required this.art});

  static const _facts = [
    ('store', 'Zakupy w lokalnym sklepie — całe zamówienie z jednego miejsca.'),
    ('clock', 'Ty wybierasz dzień i godziny dostawy.'),
    ('delivery', 'Status zamówienia widzisz na bieżąco.'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Container(
      padding: const EdgeInsets.all(ZzSpace.xxxl),
      decoration: BoxDecoration(color: p.brandTint, borderRadius: BorderRadius.circular(ZzRadius.panel)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: art),
          const SizedBox(height: ZzSpace.xxl),
          Text(
            'Zakupy z dostawą pod drzwi',
            style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 22, height: 1.25),
          ),
          const SizedBox(height: ZzSpace.lg),
          for (final (icon, text) in _facts)
            Padding(
              padding: const EdgeInsets.only(bottom: ZzSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_icon(icon), size: 20, color: p.brandStrong),
                  const SizedBox(width: ZzSpace.md),
                  Expanded(
                    child: Text(text, style: TextStyle(color: p.text, height: 1.4)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static IconData _icon(String n) => switch (n) {
    'store' => Icons.storefront_outlined,
    'clock' => Icons.schedule,
    _ => Icons.local_shipping_outlined,
  };
}

/// Przełącznik dwóch trybów (np. Logowanie / Rejestracja): dwie zakładki w pigułce, 48 px.
class ZzModeSwitch extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  const ZzModeSwitch({super.key, required this.labels, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Container(
      height: zzMinTouch,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(ZzRadius.pill)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: i == selected,
                button: true,
                inMutuallyExclusiveGroup: true,
                label: labels[i],
                excludeSemantics: true,
                child: Material(
                  color: i == selected ? p.card : Colors.transparent,
                  elevation: i == selected ? 1 : 0,
                  shadowColor: p.border,
                  borderRadius: BorderRadius.circular(ZzRadius.pill),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(ZzRadius.pill),
                    onTap: i == selected ? null : () => onChanged(i),
                    child: Center(
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: i == selected ? p.heading : p.textMuted,
                          fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Komunikat błędu formularza pod przyciskiem — czytnik ekranu odczytuje go od razu (`liveRegion`).
class ZzFieldError extends StatelessWidget {
  final String text;
  const ZzFieldError(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: ZzSpace.md),
    child: Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline, size: 18, color: context.zz.danger),
          ),
          const SizedBox(width: ZzSpace.sm),
          Expanded(
            child: Text(text, style: TextStyle(color: context.zz.danger, height: 1.35)),
          ),
        ],
      ),
    ),
  );
}

/// Ramka z tytułem i listą kroków („Co dalej?").
class ZzInfoList extends StatelessWidget {
  final String title;
  final List<String> lines;
  const ZzInfoList({super.key, required this.title, required this.lines});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Container(
      padding: const EdgeInsets.all(ZzSpace.lg),
      decoration: BoxDecoration(
        color: p.card,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(ZzRadius.field),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: ZzSpace.xs),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: ZzSpace.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.brandTint, shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(color: p.brandStrong, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: ZzSpace.md),
                  Expanded(
                    child: Text(lines[i], style: TextStyle(color: p.text, height: 1.4)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ostrzeżenie, że poczta w tym środowisku to atrapa (link nie dotrze).
class ZzMockMailNotice extends StatelessWidget {
  const ZzMockMailNotice({super.key});

  @override
  Widget build(BuildContext context) => const ZzNotice(
    key: Key('mock-mail-notice'),
    kind: ZzNoticeKind.warning,
    title: 'Poczta w tym środowisku to atrapa',
    message: 'Wiadomości nie są wysyłane, więc link nie dotrze. Skontaktuj się z obsługą Dowózka.pl.',
    margin: EdgeInsets.only(bottom: ZzSpace.lg),
  );
}
