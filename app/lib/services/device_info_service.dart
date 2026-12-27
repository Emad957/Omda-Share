import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../core/logger.dart';
import '../domain/models/device_info.dart';
import '../transports/lan/network_interface_helper.dart';

class DeviceInfoService {
  static const String _prefKeyDeviceId = 'omda_device_id';
  static const String _prefKeyDeviceName = 'omda_device_name';

  final DeviceInfoPlugin _plugin = DeviceInfoPlugin();
  DeviceInfo? _cachedDeviceInfo;
  String? _systemName;

  /// Loads or generates a persistent device ID and device name
  Future<DeviceInfo> getLocalDeviceInfo({int port = AppConstants.defaultTransferPort}) async {
    if (_cachedDeviceInfo != null) {
      final freshIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
      _cachedDeviceInfo = _cachedDeviceInfo!.copyWith(
        ipAddresses: freshIps,
        port: port,
        lastSeen: DateTime.now(),
      );
      return _cachedDeviceInfo!;
    }

    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_prefKeyDeviceId);
    if (deviceId == null) {
      deviceId = CryptoUtils.generateSessionToken(12);
      await prefs.setString(_prefKeyDeviceId, deviceId);
    }

    var customName = prefs.getString(_prefKeyDeviceName);
    var systemName = 'OmdaDevice';
    var deviceType = DeviceType.desktop;
    var os = 'windows';

    try {
      if (Platform.isAndroid) {
        os = 'android';
        deviceType = DeviceType.phone;
        final androidInfo = await _plugin.androidInfo;
        systemName = '${androidInfo.brand} ${androidInfo.model}'.trim();
      } else if (Platform.isWindows) {
        os = 'windows';
        deviceType = DeviceType.desktop;
        final winInfo = await _plugin.windowsInfo;
        systemName = winInfo.computerName.isNotEmpty ? winInfo.computerName : 'Windows PC';
      } else if (Platform.isMacOS) {
        os = 'macos';
        deviceType = DeviceType.desktop;
        final macInfo = await _plugin.macOsInfo;
        systemName = macInfo.computerName;
      } else if (Platform.isLinux) {
        os = 'linux';
        deviceType = DeviceType.desktop;
        final linuxInfo = await _plugin.linuxInfo;
        systemName = Platform.localHostname.isNotEmpty
            ? Platform.localHostname
            : linuxInfo.name;
      } else if (Platform.isIOS) {
        os = 'ios';
        deviceType = DeviceType.phone;
        final iosInfo = await _plugin.iosInfo;
        systemName = iosInfo.name;
      }
    } catch (e) {
      AppLogger.warning('Failed to query native device info: $e');
    }

    _systemName = systemName;
    final name = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : systemName;
    final ips = await NetworkInterfaceHelper.getLocalIPv4Addresses();

    _cachedDeviceInfo = DeviceInfo(
      id: deviceId,
      name: name,
      deviceType: deviceType,
      ipAddresses: ips,
      port: port,
      os: os,
      protocolVersion: AppConstants.protocolVersion,
      lastSeen: DateTime.now(),
    );

    return _cachedDeviceInfo!;
  }

  /// Updates custom device name; clears it and restores the system name when blank.
  Future<void> updateCustomName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_prefKeyDeviceName);
      if (_cachedDeviceInfo != null) {
        final fallbackName =
            (_systemName != null && _systemName!.isNotEmpty) ? _systemName! : 'OmdaDevice';
        _cachedDeviceInfo = _cachedDeviceInfo!.copyWith(name: fallbackName);
      }
      return;
    }

    await prefs.setString(_prefKeyDeviceName, trimmed);
    if (_cachedDeviceInfo != null) {
      _cachedDeviceInfo = _cachedDeviceInfo!.copyWith(name: trimmed);
    }
  }
}
