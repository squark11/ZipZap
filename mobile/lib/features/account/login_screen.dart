import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/google/google_sign_in_service.dart';
import '../../core/config/public_config.dart';
import '../../core/navigation/last_store.dart';
import '../../core/providers.dart';
import '../../core/router/redirects.dart';
import '../../core/theme/zz_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/widgets/captcha_field.dart';
import '../../core/widgets/zz_icon.dart';

/// Logowanie i rejestracja klienta (E3-6): wspólny układ z ilustracją, przełącznik trybu na górze, błędy pod
/// przyciskiem (czytnik ekranu je odczytuje). Pola i reguły walidacji — bez zmian.
class LoginScreen extends ConsumerStatefulWidget {
  final String? redirect;
  const LoginScreen({super.key, this.redirect});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _fullName = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  String? _captchaToken;
  String? _error;

  // Logowanie Google (konfiguracja z panelu): przycisk pokazujemy po inicjalizacji usługi Google.
  StreamSubscription<String>? _googleTokens;
  StreamSubscription<Object>? _googleErrors;
  String? _googleClientId;
  bool _googleReady = false;
  bool _googleUnavailable = false;

  @override
  void initState() {
    super.initState();
    ref.read(publicConfigProvider.future).then(_initGoogle, onError: (_) {});
  }

  void _initGoogle(PublicConfig config) {
    if (!mounted || !config.googleEnabled || _googleClientId != null) return;
    _googleClientId = config.googleClientId;
    final google = ref.read(googleSignInServiceProvider);
    _googleTokens = google.idTokens.listen(_loginWithGoogle);
    _googleErrors = google.errors.listen((_) {
      if (mounted) {
        setState(() => _error = 'Nie udało się zalogować przez Google. Spróbuj ponownie albo użyj adresu e-mail.');
      }
    });
    google
        .init(config.googleClientId!.trim())
        .then(
          (_) => mounted ? setState(() => _googleReady = true) : null,
          onError: (_) => mounted ? setState(() => _googleUnavailable = true) : null,
        );
  }

  Future<void> _loginWithGoogle(String idToken) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).loginWithGoogle(idToken);
      _afterLogin();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Wracamy tam, skąd przyszło logowanie (tylko ścieżka w aplikacji), a bez wskazanego celu —
  /// do oferty ostatnio oglądanego sklepu (np. otwartego z kodu QR), nie na listę wszystkich sklepów.
  void _afterLogin() {
    if (mounted) {
      context.go(safeInternalRedirect(widget.redirect) ?? ref.read(lastStoreProvider)?.path ?? '/stores');
    }
  }

  @override
  void dispose() {
    _googleTokens?.cancel();
    _googleErrors?.cancel();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _fullName.dispose();
    super.dispose();
  }

  /// Reguły jak przed E3-6 (kolejność i treść komunikatów).
  String? _validate(bool captchaEnabled) {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return 'Podaj e-mail i hasło.';
    if (_register && _fullName.text.trim().isEmpty) return 'Podaj imię i nazwisko.';
    if (_register && _password.text.length < 6) return 'Hasło musi mieć co najmniej 6 znaków.';
    if (_register && _password.text != _confirmPassword.text) return 'Hasła nie są takie same.';
    if (_register && captchaEnabled && (_captchaToken == null || _captchaToken!.isEmpty)) {
      return 'Potwierdź, że nie jesteś robotem.';
    }
    return null;
  }

  Future<void> _submit(bool captchaEnabled) async {
    if (_busy) return;
    final invalid = _validate(captchaEnabled);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ctrl = ref.read(authControllerProvider.notifier);
      if (_register) {
        await ctrl.register(_email.text.trim(), _password.text, _fullName.text.trim(), captchaToken: _captchaToken);
      } else {
        await ctrl.login(_email.text.trim(), _password.text);
      }
      _afterLogin();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setMode(bool register) => setState(() {
    _register = register;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(publicConfigProvider).valueOrNull;
    final captchaEnabled = config?.captchaEnabled ?? false;
    final p = context.zz;
    return Scaffold(
      appBar: AppBar(leading: const ZzBackOrClose(), title: Text(_register ? 'Rejestracja' : 'Logowanie')),
      body: AutofillGroup(
        child: ZzAuthLayout(
          title: _register ? 'Załóż konto' : 'Zaloguj się',
          subtitle: 'Konto potrzebne jest przy składaniu zamówienia.',
          compactArt: _register,
          top: ZzModeSwitch(
            labels: const ['Logowanie', 'Rejestracja'],
            selected: _register ? 1 : 0,
            onChanged: (i) => _setMode(i == 1),
          ),
          children: [
            if (_register) ...[
              TextField(
                controller: _fullName,
                autofillHints: const [AutofillHints.name],
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Imię i nazwisko'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'E-mail'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _password,
              obscureText: _obscure,
              autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Hasło',
                helperText: _register ? 'Min. 6 znaków' : null,
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Pokaż hasło' : 'Ukryj hasło',
                  icon: ZzIcon(_obscure ? 'eye' : 'eye_off', size: 22, color: p.textMuted),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              textInputAction: _register ? TextInputAction.next : TextInputAction.done,
              onSubmitted: _register ? null : (_) => _submit(captchaEnabled),
            ),
            if (_register) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _confirmPassword,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Powtórz hasło'),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(captchaEnabled),
              ),
            ] else
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push('/forgot-password', extra: _email.text.trim()),
                  child: const Text('Nie pamiętasz hasła?'),
                ),
              ),
            if (_register && captchaEnabled)
              CaptchaField(siteKey: config?.captchaSiteKey, onToken: (t) => setState(() => _captchaToken = t)),
            SizedBox(height: _register ? ZzSpace.xl : ZzSpace.sm),
            ElevatedButton(
              onPressed: _busy ? null : () => _submit(captchaEnabled),
              child: _busy
                  ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2, color: p.onBrand))
                  : Text(_register ? 'Zarejestruj się' : 'Zaloguj się'),
            ),
            if (_error != null) ZzFieldError(_error!),
            // Logowanie Google — gdy włączone w panelu (Client ID); bez martwego przycisku.
            if (config?.googleEnabled ?? false) ...[
              const SizedBox(height: ZzSpace.lg),
              const _OrDivider(),
              const SizedBox(height: ZzSpace.lg),
              if (_googleReady)
                LayoutBuilder(
                  builder: (_, c) =>
                      Center(child: ref.read(googleSignInServiceProvider).button(width: math.min(c.maxWidth, 400))),
                )
              else if (_googleUnavailable)
                Text(
                  'Logowanie przez Google jest chwilowo niedostępne — użyj adresu e-mail.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textMuted, fontSize: 13),
                )
              else
                const SizedBox(height: 44),
            ],
          ],
        ),
      ),
    );
  }
}

/// „albo" między logowaniem e-mailem a logowaniem Google.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final p = context.zz;
    final line = Expanded(child: Divider(color: p.border, height: 1));
    return Row(
      children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ZzSpace.md),
          child: Text('albo', style: TextStyle(color: p.textMuted, fontSize: 13)),
        ),
        line,
      ],
    );
  }
}
