import 'dart:io';
import 'package:permission_handler/permission_handler.dart';
import '../core/logger.dart';

/// Which of the two permission groups the app cares about are granted.
class PermissionResult {
  final bool storage;
  final bool discovery;

  const PermissionResult({required this.storage, required this.discovery});

  bool get allGranted => storage && discovery;
}

class PermissionService {
  /// Checks and requests all required permissions cleanly.
  ///
  /// Returns true only when the permissions the transfer path actually needs
  /// are granted — it used to return true unconditionally, which hid denials.
  static Future<bool> requestRequiredPermissions() async {
    if (!Platform.isAndroid) return true;

    try {
      final permissionsToRequest = <Permission>[
        Permission.storage,
        Permission.location,
        Permission.nearbyWifiDevices,
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.bluetoothAdvertise,
        Permission.notification,
        Permission.photos,
        Permission.videos,
        Permission.audio,
      ];

      final statuses = await permissionsToRequest.request();
      for (final entry in statuses.entries) {
        AppLogger.info('Permission ${entry.key}: ${entry.value}');
      }

      // Check MANAGE_EXTERNAL_STORAGE for Android 11+ (API 30+)
      var storageGranted = statuses[Permission.storage]?.isGranted ?? false;
      try {
        final manageStatus = await Permission.manageExternalStorage.status;
        AppLogger.info('MANAGE_EXTERNAL_STORAGE status: $manageStatus');
        if (!manageStatus.isGranted) {
          final requested = await Permission.manageExternalStorage.request();
          storageGranted = storageGranted || requested.isGranted;
        } else {
          storageGranted = true;
        }
      } catch (err) {
        AppLogger.warning('manageExternalStorage check exception: $err');
      }

      // Discovery needs one of these to see other devices on modern Android.
      final discoveryGranted =
          (statuses[Permission.nearbyWifiDevices]?.isGranted ?? false) ||
              (statuses[Permission.location]?.isGranted ?? false);

      _lastResult = PermissionResult(
        storage: storageGranted,
        discovery: discoveryGranted,
      );
      AppLogger.info(
        'Permission summary: storage=$storageGranted discovery=$discoveryGranted',
      );
      return storageGranted && discoveryGranted;
    } catch (e, st) {
      AppLogger.error('Failed to request permissions', e, st);
      return false;
    }
  }

  static PermissionResult? _lastResult;

  /// Result of the last [requestRequiredPermissions] call, for the UI.
  static PermissionResult? get lastResult => _lastResult;

  /// Checks if nearby Wi-Fi permissions are granted
  static Future<bool> hasNearbyPermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      final nearby = await Permission.nearbyWifiDevices.status;
      final location = await Permission.location.status;
      return nearby.isGranted || location.isGranted;
    } catch (_) {
      return true;
    }
  }

  /// Checks if storage permissions are granted
  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return true;
    try {
      if (await Permission.storage.isGranted) return true;
      if (await Permission.manageExternalStorage.isGranted) return true;
      if (await Permission.photos.isGranted || await Permission.videos.isGranted) return true;
    } catch (_) {}
    return false;
  }

  /// Checks if camera permission is granted
  static Future<bool> hasCameraPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      return await Permission.camera.isGranted;
    } catch (_) {
      return true;
    }
  }
}
