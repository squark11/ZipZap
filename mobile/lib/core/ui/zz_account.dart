import 'package:flutter/material.dart';

import '../../models/address.dart';
import '../theme/zz_theme.dart';
import 'zz_auth.dart';

/// Nagłówek konta (E3-7): inicjały, imię i nazwisko, e-mail.
class ZzProfileHeader extends StatelessWidget {
  final String name;
  final String email;
  const ZzProfileHeader({super.key, required this.name, required this.email});

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Semantics(
      container: true,
      label: email.isEmpty ? name : '$name, $email',
      excludeSemantics: true,
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.brandTint, shape: BoxShape.circle),
            child: Text(
              initials(name),
              style: TextStyle(color: p.brandStrong, fontWeight: FontWeight.w700, fontSize: 20),
            ),
          ),
          const SizedBox(width: ZzSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 18),
                ),
                if (email.isNotEmpty)
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Grupa pozycji menu w jednej karcie, z nagłówkiem sekcji nad nią.
class ZzMenuGroup extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const ZzMenuGroup({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, indent: 56, color: p.border));
      rows.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(ZzSpace.xs, 0, 0, ZzSpace.sm),
            child: Semantics(
              header: true,
              child: Text(
                title!,
                style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: 0.2),
              ),
            ),
          ),
        Material(
          color: p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ZzRadius.card),
            side: BorderSide(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: rows),
        ),
      ],
    );
  }
}

/// Pozycja menu: ikona, tytuł, opcjonalny opis i licznik, strzałka. Co najmniej 56 px wysokości.
class ZzMenuRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;

  /// Licznik po prawej (np. nieprzeczytane powiadomienia); 0/null = brak.
  final int? badge;
  final VoidCallback? onTap;

  const ZzMenuRow({super.key, required this.leading, required this.title, this.subtitle, this.badge, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final count = badge ?? 0;
    return Semantics(
      button: true,
      label: [title, ?subtitle, if (count > 0) 'nowe: $count'].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: ZzSpace.lg, vertical: 10),
            child: Row(
              children: [
                SizedBox(width: 24, child: Center(child: leading)),
                const SizedBox(width: ZzSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
                      ),
                      if (subtitle != null) Text(subtitle!, style: TextStyle(color: p.textMuted, fontSize: 13)),
                    ],
                  ),
                ),
                if (count > 0) ...[
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: p.brandStrong, borderRadius: BorderRadius.circular(ZzRadius.pill)),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.onBrand, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: ZzSpace.sm),
                ],
                Icon(Icons.chevron_right, size: 20, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Karta zapisanego adresu (E3-7, dawniej `_AddressCard`): etykieta, plakietka „Domyślny", adres, uwagi, akcje.
class ZzAddressCard extends StatelessWidget {
  final Address address;
  final VoidCallback? onSetDefault;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ZzAddressCard({super.key, required this.address, this.onSetDefault, this.onEdit, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final a = address;
    final hasNotes = a.notes != null && a.notes!.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(ZzSpace.lg, 14, ZzSpace.sm, ZzSpace.xs),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(ZzRadius.card),
        border: Border.all(color: a.isDefault ? p.brandStrong : p.border, width: a.isDefault ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.location_on_outlined, size: 20, color: p.brandStrong),
              ),
              const SizedBox(width: ZzSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: ZzSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          a.label.isEmpty ? 'Adres' : a.label,
                          style: TextStyle(color: p.heading, fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                        if (a.isDefault)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.brandTint,
                              borderRadius: BorderRadius.circular(ZzRadius.pill),
                            ),
                            child: Text(
                              'Domyślny',
                              style: TextStyle(color: p.brandStrong, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(a.oneLine, style: TextStyle(color: p.text, height: 1.35)),
                    if (hasNotes)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Uwagi: ${a.notes}', style: TextStyle(color: p.textMuted, fontSize: 13)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: ZzSpace.xs),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (!a.isDefault && onSetDefault != null)
                TextButton(onPressed: onSetDefault, child: const Text('Ustaw domyślny')),
              if (onEdit != null) TextButton(onPressed: onEdit, child: const Text('Edytuj')),
              if (onDelete != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  onPressed: onDelete,
                  child: const Text('Usuń'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Formularz adresu w arkuszu dolnym (E3-7, dawniej `_AddressForm`). Zapis przez [onSave] (mapa jak w API);
/// błąd zapisu ([onSave] rzuca) pokazany w formularzu. Reguły walidacji bez zmian.
class ZzAddressForm extends StatefulWidget {
  final Address? existing;
  final Future<void> Function(Map<String, dynamic> body) onSave;

  /// Komunikat z wyjątku zapisu (np. `ApiException.message`); domyślnie ogólny.
  final String Function(Object error)? errorText;

  const ZzAddressForm({super.key, required this.existing, required this.onSave, this.errorText});

  @override
  State<ZzAddressForm> createState() => _ZzAddressFormState();
}

class _ZzAddressFormState extends State<ZzAddressForm> {
  late final TextEditingController _label;
  late final TextEditingController _street;
  late final TextEditingController _building;
  late final TextEditingController _apartment;
  late final TextEditingController _postal;
  late final TextEditingController _city;
  late final TextEditingController _notes;
  late bool _default;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final a = widget.existing;
    _label = TextEditingController(text: a?.label ?? 'Dom');
    _street = TextEditingController(text: a?.street ?? '');
    _building = TextEditingController(text: a?.buildingNo ?? '');
    _apartment = TextEditingController(text: a?.apartmentNo ?? '');
    _postal = TextEditingController(text: a?.postalCode ?? '');
    _city = TextEditingController(text: a?.city ?? '');
    _notes = TextEditingController(text: a?.notes ?? '');
    _default = a?.isDefault ?? false;
  }

  @override
  void dispose() {
    for (final c in [_label, _street, _building, _apartment, _postal, _city, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final postalDigits = _postal.text.replaceAll(RegExp(r'\D'), '');
    if (_street.text.trim().isEmpty || _building.text.trim().isEmpty || _city.text.trim().isEmpty) {
      setState(() => _error = 'Podaj ulicę, numer domu i miasto.');
      return;
    }
    if (postalDigits.length != 5) {
      setState(() => _error = 'Podaj poprawny kod pocztowy (XX-XXX).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave({
        'label': _label.text.trim(),
        'street': _street.text.trim(),
        'buildingNo': _building.text.trim(),
        'apartmentNo': _apartment.text.trim().isEmpty ? null : _apartment.text.trim(),
        'postalCode': _postal.text.trim(),
        'city': _city.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        'isDefault': _default,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = widget.errorText?.call(e) ?? 'Nie udało się zapisać adresu.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    const gap = SizedBox(height: ZzSpace.md);
    return Padding(
      padding: EdgeInsets.fromLTRB(ZzSpace.xl, ZzSpace.sm, ZzSpace.xl, ZzSpace.xl + bottom),
      child: SingleChildScrollView(
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  widget.existing == null ? 'Nowy adres' : 'Edytuj adres',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: ZzSpace.lg),
              TextField(
                controller: _label,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Etykieta',
                  hintText: 'np. Dom, Praca',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
              gap,
              TextField(
                controller: _street,
                autofillHints: const [AutofillHints.streetAddressLine1],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Ulica',
                  hintText: 'np. Zakopiańska',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _building,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Nr domu',
                        hintText: 'np. 12',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                    ),
                  ),
                  const SizedBox(width: ZzSpace.md),
                  Expanded(
                    child: TextField(
                      controller: _apartment,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Nr lokalu',
                        hintText: 'opcjonalnie',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                    ),
                  ),
                ],
              ),
              gap,
              Row(
                children: [
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _postal,
                      keyboardType: TextInputType.datetime,
                      autofillHints: const [AutofillHints.postalCode],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Kod pocztowy',
                        hintText: '00-000',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                    ),
                  ),
                  const SizedBox(width: ZzSpace.md),
                  Expanded(
                    child: TextField(
                      controller: _city,
                      autofillHints: const [AutofillHints.addressCity],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Miasto',
                        hintText: 'np. Raba Wyżna',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                    ),
                  ),
                ],
              ),
              gap,
              TextField(
                controller: _notes,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(
                  labelText: 'Uwagi dla kuriera',
                  hintText: 'opcjonalnie, np. brama od podwórza',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
              const SizedBox(height: ZzSpace.xs),
              CheckboxListTile(
                value: _default,
                onChanged: (v) => setState(() => _default = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                activeColor: p.brandStrong,
                title: const Text('Ustaw jako domyślny'),
              ),
              const SizedBox(height: ZzSpace.sm),
              ElevatedButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: p.onBrand),
                      )
                    : const Text('Zapisz adres'),
              ),
              if (_error != null) ZzFieldError(_error!),
            ],
          ),
        ),
      ),
    );
  }
}

/// Karta powiadomienia (E3-7): ikona, tytuł, opis, czas; nieprzeczytane — pogrubione z kropką.
class ZzNotificationCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? detail;
  final String time;
  final bool unread;
  final VoidCallback? onTap;

  const ZzNotificationCard({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    required this.time,
    required this.unread,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    return Semantics(
      button: onTap != null,
      label: [if (unread) 'Nowe', title, ?detail, time].join(', '),
      excludeSemantics: true,
      child: Material(
        color: unread ? p.card : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZzRadius.field),
          side: BorderSide(color: unread ? p.brandStrong.withValues(alpha: 0.35) : p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: unread ? p.brandTint : p.card, shape: BoxShape.circle),
                  child: Icon(icon, size: 20, color: unread ? p.brandStrong : p.textMuted),
                ),
                const SizedBox(width: ZzSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(color: p.text, fontWeight: unread ? FontWeight.w700 : FontWeight.w500),
                            ),
                          ),
                          const SizedBox(width: ZzSpace.sm),
                          Text(time, style: TextStyle(color: p.textMuted, fontSize: 12)),
                        ],
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 2),
                        Text(detail!, style: TextStyle(color: p.textMuted, fontSize: 13, height: 1.35)),
                      ],
                    ],
                  ),
                ),
                if (unread) ...[
                  const SizedBox(width: ZzSpace.sm),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: p.brandStrong, shape: BoxShape.circle),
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
