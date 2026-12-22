import 'dart:async';
import '../models/device_info.dart';

abstract class DiscoveryService {
  /// Stream emitting the active list of discovered nearby devices
  Stream<List<DeviceInfo>> get discoveredDevicesStream;

  /// Current snapshot of discovered devices
  List<DeviceInfo> get currentDevices;

  /// Starts scanning/listening for nearby peers
  Future<void> startDiscovery();

  /// Stops scanning
  Future<void> stopDiscovery();

  /// Starts broadcasting/advertising this device to the local network
  Future<void> startAdvertising(DeviceInfo myInfo);

  /// Stops broadcasting
  Future<void> stopAdvertising();

  /// Release resources
  Future<void> dispose();
}
