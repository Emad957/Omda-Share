/// Summary of runtime permissions (always granted on Desktop platforms).
class PermissionResult {
  final bool storage;
  final bool discovery;

  const PermissionResult({required this.storage, required this.discovery});

  bool get allGranted => storage && discovery;
}

class PermissionService {
  static const PermissionResult _desktopResult =
      PermissionResult(storage: true, discovery: true);

  /// Desktop platforms (Windows, Linux, macOS) do not require mobile runtime
  /// storage/nearby/camera permissions.
  static Future<bool> requestRequiredPermissions() async => true;

  static PermissionResult? get lastResult => _desktopResult;

  static Future<bool> hasNearbyPermissions() async => true;

  static Future<bool> hasStoragePermission() async => true;

  static Future<bool> hasCameraPermission() async => true;
}
