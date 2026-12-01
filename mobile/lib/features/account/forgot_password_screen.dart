import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';

/// Prośba o link resetu hasła. Odpowiedź jest zawsze taka sama (nie zdradzamy, czy konto istnieje).
/// Link z e-maila otwiera wspólną stronę resetu Dowózka.pl w przeglądarce (ta sama dla kont klientów, sklepów
/// i kierowców) — po ustawieniu nowego hasła klient wraca do aplikacji i loguje się.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  final String? initialEmail;
  const ForgotPasswordScreen({super.key, this.initialEmail});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static const resendAfter = 60;

  late final _email = TextEditingController(text: widget.initialEmail ?? '');
  bool _busy = false;
  String? _sentTo;
  String? _error;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Podaj poprawny adres e-mail.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).forgotPassword(email);
      if (!mounted) return;
      setState(() => _sentTo = email);
      _startCooldown();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(ApiException e) {
    if (e.isNetwork) return 'Nie udało się połączyć z serwerem — sprawdź internet i spróbuj ponownie.';
    if (e.statusCode == 429) return 'Zbyt wiele prób. Spróbuj ponownie za minutę.';
    return 'Nie udało się wysłać prośby — spróbuj ponownie.';
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = resendAfter);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _cooldown = _cooldown > 0 ? _cooldown - 1 : 0);
      if (_cooldown == 0) t.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mailIsMock = ref.watch(publicConfigProvider).valueOrNull?.mailIsMock ?? false;
    final sentTo = _sentTo;
    final busySpinner = SizedBox(
      height: 22,
      width: 22,
      child: CircularProgressIndicator(strokeWidth: 2, color: context.zz.onBrand),
    );
    return Scaffold(
      appBar: AppBar(
        leading: const ZzBackOrClose(fallback: '/login'),
        title: const Text('Odzyskiwanie hasła'),
      ),
      body: sentTo != null
          ? ZzAuthLayout(
              key: const ValueKey('forgot-sent'),
              illustration: 'assets/svg/illustrations/state_success.svg',
              title: 'Sprawdź skrzynkę',
              subtitle:
                  'Jeśli istnieje konto z adresem $sentTo, wysłaliśmy na nie link do zmiany hasła. '
                  'Link jest ważny 1 godzinę.',
              children: [
                if (mailIsMock) const ZzMockMailNotice(),
                const ZzInfoList(
                  title: 'Co dalej?',
                  lines: [
                    'Otwórz link z wiadomości — strona Dowózka.pl otworzy się w przeglądarce.',
                    'Ustaw nowe hasło, wróć do aplikacji i zaloguj się.',
                    'Nie widzisz wiadomości? Zajrzyj do folderu Spam lub Oferty.',
                  ],
                ),
                const SizedBox(height: ZzSpace.xl),
                ElevatedButton(
                  onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                  child: const Text('Wróć do logowania'),
                ),
                const SizedBox(height: ZzSpace.sm),
                OutlinedButton(
                  onPressed: _busy || _cooldown > 0 ? null : _submit,
                  child: Text(_cooldown > 0 ? 'Wyślij ponownie za $_cooldown s' : 'Wyślij ponownie'),
                ),
                if (_error != null) ZzFieldError(_error!),
              ],
            )
          : ZzAuthLayout(
              key: const ValueKey('forgot-form'),
              title: 'Nie pamiętasz hasła?',
              subtitle:
                  'Podaj e-mail konta — wyślemy link do ustawienia nowego hasła. '
                  'Link jest ważny 1 godzinę i działa jeden raz.',
              children: [
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'E-mail'),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: ZzSpace.lg),
                if (mailIsMock) const ZzMockMailNotice(),
                ElevatedButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy ? busySpinner : const Text('Wyślij link'),
                ),
                if (_error != null) ZzFieldError(_error!),
                const SizedBox(height: ZzSpace.sm),
                Center(
                  child: TextButton(
                    onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                    child: const Text('Wróć do logowania'),
                  ),
                ),
              ],
            ),
    );
  }
}
