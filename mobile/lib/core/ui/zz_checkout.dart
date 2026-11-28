import 'package:flutter/material.dart';

import '../theme/zz_theme.dart';

/// Wysokość paska postępu kroków (budżet „bez przewijania" przy 360 × 600 — plan E3-4 pkt 3a).
const zzStepProgressHeight = 40.0;

/// Pasek postępu kroków: „Krok 2 z 3 · Termin" + odcinki. Opcjonalna etykieta po prawej (tryb testowy).
class ZzStepProgress extends StatelessWidget {
  final int step; // 1..total
  final int total;
  final String title;

  /// Krótka etykieta po prawej (np. „Zamówienie testowe") i jej pełny opis dla czytnika ekranu.
  final String? badge;
  final String? badgeSemantics;

  const ZzStepProgress({
    super.key,
    required this.step,
    required this.title,
    this.total = 3,
    this.badge,
    this.badgeSemantics,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final semantics = 'Krok $step z $total: $title${badge == null ? '' : '. ${badgeSemantics ?? badge}'}';
    return Semantics(
      container: true,
      label: semantics,
      child: ExcludeSemantics(
        child: SizedBox(
          height: zzStepProgressHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(ZzSpace.screen, 6, ZzSpace.screen, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Krok $step z $total · $title',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 13, height: 1.2),
                      ),
                      Row(
                        children: [
                          for (var i = 1; i <= total; i++) ...[
                            if (i > 1) const SizedBox(width: 4),
                            Expanded(
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: i <= step ? p.brandStrong : p.border,
                                  borderRadius: BorderRadius.circular(ZzRadius.pill),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: ZzSpace.md),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: p.brandTint, borderRadius: BorderRadius.circular(ZzRadius.pill)),
                    child: Text(
                      badge!,
                      style: TextStyle(color: p.brandStrong, fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wysokość wiersza wyboru (strefa dostawy) — pole dotyku 48 px.
const zzChoiceHeight = 48.0;

/// Wiersz wyboru jednej z opcji (radio): nazwa po lewej, wartość (np. opłata) po prawej.
class ZzChoiceCard extends StatelessWidget {
  final String title;
  final String? trailing;
  final bool selected;
  final VoidCallback? onTap;

  const ZzChoiceCard({super.key, required this.title, this.trailing, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: onTap != null,
      label: trailing == null ? title : '$title, $trailing',
      excludeSemantics: true,
      child: Material(
        color: selected ? p.brandTint : p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZzRadius.field),
          side: BorderSide(color: selected ? p.brandStrong : p.border, width: selected ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: zzChoiceHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZzSpace.md),
              child: Row(
                children: [
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected ? p.brandStrong : p.textMuted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: ZzSpace.sm),
                    Text(
                      trailing!,
                      style: TextStyle(color: p.text, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wysokość chipu dnia / godziny w siatce terminów.
const zzSlotChipHeight = 48.0;

/// Chip terminu w siatce (dzień albo godzina). Wyłączony = przekreślona szarość (brak miejsc / za wcześnie).
class ZzSlotCard extends StatelessWidget {
  final String label;
  final String? sublabel;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  /// Pełny opis dla czytnika (np. „Jutro, 13:00–15:00, wolne miejsca: 4").
  final String? semanticLabel;

  const ZzSlotCard({
    super.key,
    required this.label,
    this.sublabel,
    required this.selected,
    this.enabled = true,
    this.onTap,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final active = enabled && onTap != null;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: active,
      label: semanticLabel ?? [label, ?sublabel].join(', '),
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Material(
          color: selected ? p.brandTint : p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ZzRadius.field),
            side: BorderSide(color: selected ? p.brandStrong : p.border, width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: active ? onTap : null,
            child: SizedBox(
              height: zzSlotChipHeight,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? p.brandStrong : p.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          height: 1.15,
                        ),
                      ),
                      if (sublabel != null)
                        Text(
                          sublabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.textMuted, fontSize: 11, height: 1.15),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wiersz podsumowania z akcją „Zmień" (skok do kroku). Wartość w jednej linii z wielokropkiem — pełny tekst
/// w etykiecie dla czytnika ekranu.
class ZzEditableRow extends StatelessWidget {
  final IconData icon;
  final String value;
  final String semanticLabel;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool warn;

  const ZzEditableRow({
    super.key,
    required this.icon,
    required this.value,
    required this.semanticLabel,
    this.actionLabel = 'Zmień',
    this.onAction,
    this.warn = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return SizedBox(
      height: zzMinTouch,
      child: Row(
        children: [
          Icon(icon, size: 20, color: warn ? p.warning : p.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              label: semanticLabel,
              excludeSemantics: true,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: warn ? p.warning : p.text, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (onAction != null)
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel, semanticsLabel: '$actionLabel: $semanticLabel'),
            ),
        ],
      ),
    );
  }
}

/// Pasek akcji przyklejony do dołu ekranu (nad klawiaturą): opcjonalna podpowiedź (dlaczego przycisk jest nieaktywny)
/// + „Wstecz" i przycisk główny.
class ZzActionBar extends StatelessWidget {
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool busy;
  final VoidCallback? onBack;
  final String? hint;
  final bool hintIsWarning;

  const ZzActionBar({
    super.key,
    required this.primaryLabel,
    required this.onPrimary,
    this.busy = false,
    this.onBack,
    this.hint,
    this.hintIsWarning = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Container(
      decoration: BoxDecoration(color: p.card, boxShadow: p.shadowMd),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(ZzSpace.screen, ZzSpace.md, ZzSpace.screen, ZzSpace.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  hint!,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: hintIsWarning ? p.brandStrong : p.textMuted, fontSize: 12, height: 1.3),
                ),
              ),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                if (onBack != null) ...[
                  OutlinedButton(
                    onPressed: onBack,
                    style: OutlinedButton.styleFrom(minimumSize: const Size(96, 52)),
                    child: const Text('Wstecz'),
                  ),
                  const SizedBox(width: ZzSpace.md),
                ],
                Expanded(
                  child: ElevatedButton(
                    onPressed: busy ? null : onPrimary,
                    child: busy
                        ? SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(strokeWidth: 2, color: p.onBrand),
                          )
                        : Text(primaryLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
