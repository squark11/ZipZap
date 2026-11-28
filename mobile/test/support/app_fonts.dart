import 'package:flutter/services.dart';

/// Ładuje czcionki marki (Inter, Poppins) z paczki aplikacji — testy układu „bez przewijania" liczą wtedy
/// wysokości jak na telefonie. Domyślna czcionka testów ma kwadratowe, szersze znaki i zawija teksty częściej.
Future<void> loadAppFonts() async {
  const families = {
    'Inter': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'Poppins': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  };
  for (final MapEntry(key: family, value: weights) in families.entries) {
    final loader = FontLoader(family);
    for (final w in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$w.ttf'));
    }
    await loader.load();
  }
}
