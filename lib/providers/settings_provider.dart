import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

enum AppThemeMode { light, dark, amoled }

class SettingsProvider extends ChangeNotifier {
  static const _boxName = 'settings';
  Box? _box;

  AppThemeMode _themeMode = AppThemeMode.dark;
  double _fontSize = 16.0;
  int _chordColorIndex = 0;

  static const List<Color> chordColorPalette = [
    Color(0xFF8BC34A),
    Color(0xFF4DD0E1),
    Color(0xFFFFB74D),
    Color(0xFFBA68C8),
    Color(0xFFFFEB3B),
    Color(0xFFF06292),
    Color(0xFF90CAF9),
  ];

  AppThemeMode get themeMode => _themeMode;
  double get fontSize => _fontSize;
  Color get chordColor => chordColorPalette[_chordColorIndex];

  ThemeData get themeData {
    switch (_themeMode) {
      case AppThemeMode.light:
        return ThemeData(
          useMaterial3: true,
          brightness: Brightness.light,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: Brightness.light,
          ),
        );
      case AppThemeMode.dark:
        return ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: Brightness.dark,
          ),
        );
      case AppThemeMode.amoled:
        final scheme = ColorScheme.fromSeed(
          seedColor: Colors.green,
          brightness: Brightness.dark,
        ).copyWith(surface: Colors.black);
        return ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          canvasColor: Colors.black,
          colorScheme: scheme,
        );
    }
  }

  Future<void> init() async {
    _box = await Hive.openBox(_boxName);
    _themeMode = _parseTheme(_box!.get('themeMode', defaultValue: 'dark'));
    final savedSize = _box!.get('fontSize', defaultValue: 16.0);
    _fontSize = (savedSize is num) ? savedSize.toDouble() : 16.0;
    _chordColorIndex =
        (_box!.get('chordColorIndex', defaultValue: 0) as int) %
            chordColorPalette.length;
    notifyListeners();
  }

  AppThemeMode _parseTheme(String s) {
    switch (s) {
      case 'light':
        return AppThemeMode.light;
      case 'amoled':
        return AppThemeMode.amoled;
      default:
        return AppThemeMode.dark;
    }
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    _themeMode = mode;
    await _box?.put('themeMode', mode.name);
    notifyListeners();
  }

  Future<void> setFontSize(double size) async {
    _fontSize = size.clamp(12.0, 28.0);
    await _box?.put('fontSize', _fontSize);
    notifyListeners();
  }

  Future<void> setChordColorIndex(int index) async {
    _chordColorIndex = index % chordColorPalette.length;
    await _box?.put('chordColorIndex', _chordColorIndex);
    notifyListeners();
  }

  Future<void> cycleChordColor() async {
    _chordColorIndex = (_chordColorIndex + 1) % chordColorPalette.length;
    await _box?.put('chordColorIndex', _chordColorIndex);
    notifyListeners();
  }
}
