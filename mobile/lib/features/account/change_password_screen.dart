import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    String? invalid;
    if (_current.text.isEmpty || _next.text.isEmpty) {
      invalid = 'Podaj obecne i nowe hasło.';
    } else if (_next.text.length < 6) {
      invalid = 'Nowe hasło musi mieć co najmniej 6 znaków.';
    } else if (_next.text != _confirm.text) {
      invalid = 'Hasła nie są takie same.';
    }
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).changePassword(_current.text, _next.text);
      if (mounted) {
        showZzMessage(context, 'Hasło zmienione.', kind: ZzMessageKind.success);
        context.pop();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const ZzBackOrClose(fallback: '/account'),
        title: const Text('Zmiana hasła'),
        actions: [
          IconButton(
            tooltip: _obscure ? 'Pokaż hasła' : 'Ukryj hasła',
            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 8),
          Text('Zmień hasło', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Po zmianie zostaniesz wylogowany na pozostałych urządzeniach.',
            style: TextStyle(color: context.zz.textMuted),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _current,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Obecne hasło'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _next,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Nowe hasło', helperText: 'Min. 6 znaków'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _confirm,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Powtórz nowe hasło'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2, color: context.zz.onBrand),
                  )
                : const Text('Zapisz nowe hasło'),
          ),
          if (_error != null) ZzFieldError(_error!),
        ],
      ),
    );
  }
}
