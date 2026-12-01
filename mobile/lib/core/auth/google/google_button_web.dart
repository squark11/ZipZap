import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

/// Przeglądarka: oficjalny przycisk Google Identity Services (wymagany na web — logowanie startuje z niego,
/// a wynik przychodzi strumieniem zdarzeń `GoogleSignIn.authenticationEvents`).
Widget googleButton({required double width}) => web.renderButton(
  configuration: web.GSIButtonConfiguration(
    type: web.GSIButtonType.standard,
    theme: web.GSIButtonTheme.outline,
    size: web.GSIButtonSize.large,
    text: web.GSIButtonText.continueWith,
    shape: web.GSIButtonShape.pill,
    locale: 'pl',
    minimumWidth: width,
  ),
);
