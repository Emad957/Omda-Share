import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsService extends ChangeNotifier {
  static const String _prefThemeMode = 'omda_theme_mode';
  static const String _prefLocale = 'omda_locale';
  static const String _prefAutoAcceptTrusted = 'omda_auto_accept_trusted';
  static const String _prefTrustedDevices = 'omda_trusted_devices';
  static const String _prefSaveDirectory = 'omda_save_dir';

  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  bool _autoAcceptTrusted = true;
  Set<String> _trustedDeviceIds = {};
  String? _saveDirectory;

  ThemeMode get themeMode => _themeMode;
  Locale? get locale => _locale;
  bool get autoAcceptTrusted => _autoAcceptTrusted;
  Set<String> get trustedDeviceIds => _trustedDeviceIds;
  String? get saveDirectory => _saveDirectory;

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    final themeStr = prefs.getString(_prefThemeMode);
    if (themeStr == 'dark') {
      _themeMode = ThemeMode.dark;
    } else if (themeStr == 'light') {
      _themeMode = ThemeMode.light;
    } else {
      _themeMode = ThemeMode.system;
    }

    final localeStr = prefs.getString(_prefLocale);
    if (localeStr != null && localeStr.isNotEmpty) {
      _locale = Locale(localeStr);
    }

    _autoAcceptTrusted = prefs.getBool(_prefAutoAcceptTrusted) ?? true;
    final list = prefs.getStringList(_prefTrustedDevices);
    if (list != null) {
      _trustedDeviceIds = list.toSet();
    }
    _saveDirectory = prefs.getString(_prefSaveDirectory);

    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefThemeMode, mode.name);
  }

  Future<void> setLocale(Locale? loc) async {
    _locale = loc;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (loc != null) {
      await prefs.setString(_prefLocale, loc.languageCode);
    } else {
      await prefs.remove(_prefLocale);
    }
  }

  Future<void> setAutoAcceptTrusted(bool val) async {
    _autoAcceptTrusted = val;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoAcceptTrusted, val);
  }

  Future<void> addTrustedDevice(String deviceId) async {
    _trustedDeviceIds.add(deviceId);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefTrustedDevices, _trustedDeviceIds.toList());
  }

  Future<void> removeTrustedDevice(String deviceId) async {
    _trustedDeviceIds.remove(deviceId);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefTrustedDevices, _trustedDeviceIds.toList());
  }

  Future<void> setSaveDirectory(String path) async {
    _saveDirectory = path;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSaveDirectory, path);
  }
}
