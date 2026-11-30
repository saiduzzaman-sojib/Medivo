import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/theme/theme_controller.dart';

void main() {
  test('saved keys map to theme modes, and anything unknown falls back to dark', () {
    expect(themeModeFromKey('light'), ThemeMode.light);
    expect(themeModeFromKey('system'), ThemeMode.system);
    expect(themeModeFromKey('dark'), ThemeMode.dark);
    expect(themeModeFromKey(null), ThemeMode.dark);
    expect(themeModeFromKey('nonsense'), ThemeMode.dark);
  });

  test('every theme mode survives a round trip through its key', () {
    for (final m in ThemeMode.values) {
      expect(themeModeFromKey(themeModeKey(m)), m);
    }
  });
}