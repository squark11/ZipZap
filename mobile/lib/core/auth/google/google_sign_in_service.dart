import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'google_button_stub.dart' if (dart.library.js_interop) 'google_button_web.dart' as gbtn;

/// Logowanie Google po stronie aplikacji: Google wydaje token ID, który wysyłamy do `POST /identity/google`
/// (serwer go weryfikuje i tworzy albo łączy konto). Za interfejsem — testy podstawiają atrapę bez sieci.
abstract class GoogleSignInService {
  /// Jednorazowa inicjalizacja z Client ID z konfiguracji publicznej (panel → Konfiguracja → Google).
  Future<void> init(String clientId);

  /// Tokeny ID kolejnych udanych logowań Google.
  Stream<String> get idTokens;

  /// Błędy logowania Google (np. zamknięte okno, nieautoryzowana domena).
  Stream<Object> get errors;

  Widget button({required double width});
}

class PluginGoogleSignInService implements GoogleSignInService {
  final _tokens = StreamController<String>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  Future<void>? _init;

  @override
  Future<void> init(String clientId) => _init ??= _doInit(clientId);

  Future<void> _doInit(String clientId) async {
    final g = GoogleSignIn.instance;
    await g.initialize(clientId: clientId);
    g.authenticationEvents.listen((event) {
      if (event is GoogleSignInAuthenticationEventSignIn) {
        final token = event.user.authentication.idToken;
        if (token != null && token.isNotEmpty) {
          _tokens.add(token);
        } else {
          _errors.add(StateError('Google nie zwrócił tokenu ID.'));
        }
      }
    }, onError: _errors.add);
  }

  @override
  Stream<String> get idTokens => _tokens.stream;

  @override
  Stream<Object> get errors => _errors.stream;

  @override
  Widget button({required double width}) => gbtn.googleButton(width: width);
}

final googleSignInServiceProvider = Provider<GoogleSignInService>((ref) => PluginGoogleSignInService());
