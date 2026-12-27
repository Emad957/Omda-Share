import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/logger.dart';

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
  Future<void> _writeQueue = Future<void>.value();

  ThemeMode get themeMode => _themeMode;
  Locale? get locale => _locale;
  bool get autoAcceptTrusted => _autoAcceptTrusted;
  Set<String> get trustedDeviceIds => Set.unmodifiable(_trustedDeviceIds);
  String? get saveDirectory => _saveDirectory;

  Future<void> _enqueueWrite(Future<void> Function(SharedPreferences prefs) op) {
    final next = _writeQueue.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await op(prefs);
    });
    _writeQueue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    try {
      final themeStr = prefs.getString(_prefThemeMode);
      if (themeStr == 'dark') {
        _themeMode = ThemeMode.dark;
      } else if (themeStr == 'light') {
        _themeMode = ThemeMode.light;
      } else {
        _themeMode = ThemeMode.system;
      }
    } catch (e) {
      AppLogger.warning('Failed to load theme preference: $e');
      _themeMode = ThemeMode.system;
    }

    try {
      final localeStr = prefs.getString(_prefLocale);
      _locale = (localeStr != null && localeStr.isNotEmpty)
          ? Locale(localeStr)
          : null;
    } catch (e) {
      AppLogger.warning('Failed to load locale preference: $e');
      _locale = null;
    }

    try {
      _autoAcceptTrusted = prefs.getBool(_prefAutoAcceptTrusted) ?? true;
    } catch (e) {
      AppLogger.warning('Failed to load auto-accept preference: $e');
      _autoAcceptTrusted = true;
    }

    try {
      final list = prefs.getStringList(_prefTrustedDevices);
      _trustedDeviceIds = list != null ? list.toSet() : {};
    } catch (e) {
      AppLogger.warning('Failed to load trusted devices preference: $e');
      _trustedDeviceIds = {};
    }

    try {
      _saveDirectory = prefs.getString(_prefSaveDirectory);
    } catch (e) {
      AppLogger.warning('Failed to load save directory preference: $e');
      _saveDirectory = null;
    }

    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await _enqueueWrite((prefs) => prefs.setString(_prefThemeMode, mode.name));
  }

  Future<void> setLocale(Locale? loc) async {
    _locale = loc;
    notifyListeners();
    await _enqueueWrite((prefs) async {
      if (loc != null) {
        await prefs.setString(_prefLocale, loc.languageCode);
      } else {
        await prefs.remove(_prefLocale);
      }
    });
  }

  Future<void> setAutoAcceptTrusted(bool val) async {
    _autoAcceptTrusted = val;
    notifyListeners();
    await _enqueueWrite((prefs) => prefs.setBool(_prefAutoAcceptTrusted, val));
  }

  Future<void> addTrustedDevice(String deviceId) async {
    _trustedDeviceIds.add(deviceId);
    notifyListeners();
    await _enqueueWrite(
      (prefs) => prefs.setStringList(
        _prefTrustedDevices,
        _trustedDeviceIds.toList(),
      ),
    );
  }

  Future<void> removeTrustedDevice(String deviceId) async {
    _trustedDeviceIds.remove(deviceId);
    notifyListeners();
    await _enqueueWrite(
      (prefs) => prefs.setStringList(
        _prefTrustedDevices,
        _trustedDeviceIds.toList(),
      ),
    );
  }

  Future<void> setSaveDirectory(String path) async {
    _saveDirectory = path;
    notifyListeners();
    await _enqueueWrite((prefs) => prefs.setString(_prefSaveDirectory, path));
  }
}
