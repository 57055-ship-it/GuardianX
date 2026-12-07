import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:guardianx/providers/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ThemeProvider', () {
    test('defaults to ThemeMode.system when no preference is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = ThemeProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(provider.themeMode, equals(ThemeMode.system));
      expect(provider.isSystemMode, isTrue);
    });

    test('persists and restores explicit light, dark, and system selections', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = ThemeProvider();

      await provider.setThemeMode(ThemeMode.light);
      expect(provider.themeMode, equals(ThemeMode.light));

      final reloadedLight = ThemeProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloadedLight.themeMode, equals(ThemeMode.light));

      await provider.setThemeMode(ThemeMode.dark);
      final reloadedDark = ThemeProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloadedDark.themeMode, equals(ThemeMode.dark));

      await provider.setThemeMode(ThemeMode.system);
      final reloadedSystem = ThemeProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloadedSystem.themeMode, equals(ThemeMode.system));
    });
  });
}
