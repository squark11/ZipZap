import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Poza przeglądarką (Android, testy): zwykły przycisk wywołujący okno logowania systemu.
Widget googleButton({required double width}) => SizedBox(
  width: width,
  child: OutlinedButton.icon(
    onPressed: GoogleSignIn.instance.supportsAuthenticate() ? () => GoogleSignIn.instance.authenticate() : null,
    icon: const Icon(Icons.account_circle_outlined),
    label: const Text('Kontynuuj z Google'),
  ),
);
