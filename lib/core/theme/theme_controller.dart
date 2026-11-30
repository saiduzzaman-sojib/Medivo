import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

ThemeMode themeModeFromKey(String? key) => switch (key) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };

String themeModeKey(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };

const FlutterSecureStorage _store = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);
const String _themeKey = 'medivo_theme';

/// Read once before the app starts, so the first screen already has the right colours.
Future<ThemeMode> loadSavedThemeMode() async {
  try {
    return themeModeFromKey(await _store.read(key: _themeKey));
  } catch (_) {
    return ThemeMode.dark;
  }
}

/// Overridden in main() with the saved value.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.dark);

class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  Future<void> set(ThemeMode mode) async {
    state = mode;
    try {
      await _store.write(key: _themeKey, value: themeModeKey(mode));
    } catch (_) {
      // The choice still applies for this session.
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);