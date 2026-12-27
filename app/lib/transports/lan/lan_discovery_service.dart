import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../../core/constants.dart';
import '../../core/logger.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/reverse_connect_signal.dart';
import '../../domain/transports/discovery_service.dart';
import 'network_interface_helper.dart';

class LanDiscoveryService implements DiscoveryService {
  final int port;
  RawDatagramSocket? _receiverSocket;
  RawDatagramSocket? _senderSocket;
  Timer? _beaconTimer;
  Timer? _cleanupTimer;

  DeviceInfo? _myDevice;
  final Map<String, DeviceInfo> _discoveredDevices = {};
  final StreamController<List<DeviceInfo>> _devicesController =
      StreamController<List<DeviceInfo>>.broadcast();
  final StreamController<ReverseConnectSignal> _reverseConnectController =
      StreamController<ReverseConnectSignal>.broadcast();

  bool _isDiscovering = false;
  bool _isAdvertising = false;
  bool Function(String deviceId)? isPeerStandbyConnected;

  LanDiscoveryService({this.port = AppConstants.defaultDiscoveryPort});

  @override
  Stream<List<DeviceInfo>> get discoveredDevicesStream => _devicesController.stream;

  Stream<ReverseConnectSignal> get reverseConnectStream => _reverseConnectController.stream;

  @override
  List<DeviceInfo> get currentDevices => _discoveredDevices.values.toList();

  @override
  Future<void> startDiscovery() async {
    if (_isDiscovering) return;
    _isDiscovering = true;
    AppLogger.info('Starting LAN discovery on UDP port $port');

    try {
      _receiverSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );

      _receiverSocket?.broadcastEnabled = true;
      _receiverSocket?.listen(_handleIncomingDatagram);

      // Periodically clean up stale peers
      _cleanupTimer = Timer.periodic(const Duration(seconds: 2), (_) => _cleanupStalePeers());
    } catch (e, st) {
      _isDiscovering = false;
      _cleanupTimer?.cancel();
      _cleanupTimer = null;
      _receiverSocket?.close();
      _receiverSocket = null;
      AppLogger.error('Failed to bind UDP discovery receiver socket', e, st);
    }
  }

  void _handleIncomingDatagram(RawSocketEvent event) {
    if (event == RawSocketEvent.read) {
      final dg = _receiverSocket?.receive();
      if (dg == null) return;

      try {
        final message = utf8.decode(dg.data);

        // Check for reverse connection request (used for proxy/VPN bypass)
        if (message.startsWith(AppConstants.reverseConnectMagic)) {
          final jsonString = message.substring(AppConstants.reverseConnectMagic.length).trim();
          final json = jsonDecode(jsonString) as Map<String, dynamic>;
          final signal = ReverseConnectSignal.fromJson(json);

          // Only process signals intended for our device
          if (_myDevice != null && signal.targetDeviceId.isNotEmpty && signal.targetDeviceId != _myDevice!.id) {
            return;
          }

          final senderIp = dg.address.address;
          final updatedIps = List<String>.from(signal.senderIps);
          if (!updatedIps.contains(senderIp) && senderIp != '127.0.0.1') {
            updatedIps.insert(0, senderIp);
          }

          final finalSignal = ReverseConnectSignal(
            targetDeviceId: signal.targetDeviceId,
            sessionId: signal.sessionId,
            senderDevice: signal.senderDevice,
            senderIps: updatedIps,
            senderPort: signal.senderPort,
            isPing: signal.isPing,
          );

          AppLogger.info('Received reverse connect UDP signal for session ${signal.sessionId} from ${signal.senderDevice.name} ($senderIp)');
          if (!_reverseConnectController.isClosed) {
            _reverseConnectController.add(finalSignal);
          }
          return;
        }

        if (!message.startsWith(AppConstants.broadcastMagic)) return;

        final jsonString = message.substring(AppConstants.broadcastMagic.length).trim();
        final json = jsonDecode(jsonString) as Map<String, dynamic>;
        final device = DeviceInfo.fromJson(json);

        // Ignore beacons from ourselves
        if (_myDevice != null && device.id == _myDevice!.id) {
          return;
        }

        // Add remote IP if not present in the payload
        final senderIp = dg.address.address;
        final updatedIps = List<String>.from(device.ipAddresses);
        if (!updatedIps.contains(senderIp) && senderIp != '127.0.0.1') {
          updatedIps.insert(0, senderIp);
        }

        final updatedDevice = device.copyWith(
          ipAddresses: updatedIps,
          lastSeen: DateTime.now(),
        );

        _discoveredDevices[device.id] = updatedDevice;
        _emitDevices();

        // Reply with a unicast beacon so a peer behind an access point that
        // filters broadcasts can still find us. It has to go to the discovery
        // port (not the peer's ephemeral source port, which nobody reads), and
        // it is throttled per peer so two devices cannot ping-pong forever.
        if (_myDevice != null && _senderSocket != null) {
          _replyToPeer(dg.address);
        }
      } catch (e) {
        // Silently skip malformed beacons
      }
    }
  }

  /// Registers or refreshes a peer discovered via TCP standby keepAlive
  /// (fallback when inbound UDP broadcast port 53317 is blocked by firewall/router).
  void registerExternalPeer(DeviceInfo device) {
    if (_myDevice != null && device.id == _myDevice!.id) return;
    final updated = device.copyWith(lastSeen: DateTime.now());
    _discoveredDevices[device.id] = updated;
    _emitDevices();
  }

  void _cleanupStalePeers() {
    final now = DateTime.now();
    final toRemove = <String>[];

    _discoveredDevices.forEach((id, device) {
      if (isPeerStandbyConnected?.call(id) == true) {
        _discoveredDevices[id] = device.copyWith(lastSeen: now);
      } else if (now.difference(device.lastSeen) > AppConstants.peerTimeout) {
        toRemove.add(id);
      }
    });

    if (toRemove.isNotEmpty) {
      for (final id in toRemove) {
        _discoveredDevices.remove(id);
      }
      _emitDevices();
    }

    _lastReplyAt.removeWhere(
      (_, ts) => now.difference(ts) > const Duration(minutes: 2),
    );
  }

  void _emitDevices() {
    if (!_devicesController.isClosed) {
      _devicesController.add(currentDevices);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    _isDiscovering = false;
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _receiverSocket?.close();
    _receiverSocket = null;
    _discoveredDevices.clear();
    _emitDevices();
    AppLogger.info('LAN discovery stopped');
  }

  /// Updates the advertised local device info (e.g., when Wi-Fi band changes).
  void updateLocalDevice(DeviceInfo myInfo) {
    _myDevice = myInfo;
  }

  @override
  Future<void> startAdvertising(DeviceInfo myInfo) async {
    _myDevice = myInfo;
    if (_isAdvertising) return;
    _isAdvertising = true;
    AppLogger.info('Starting LAN beacon advertising for: ${myInfo.name}');

    try {
      _senderSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      _senderSocket?.broadcastEnabled = true;

      // Send immediate beacon then schedule timer
      await _broadcastBeacon();
      _beaconTimer = Timer.periodic(
        AppConstants.discoveryBeaconInterval,
        (_) => _broadcastBeacon(),
      );
    } catch (e, st) {
      _isAdvertising = false;
      _beaconTimer?.cancel();
      _beaconTimer = null;
      _senderSocket?.close();
      _senderSocket = null;
      AppLogger.error('Failed to start LAN beacon advertiser', e, st);
    }
  }

  Future<void> _broadcastBeacon() async {
    if (_senderSocket == null || _myDevice == null) return;

    try {
      final myIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
      final device = _myDevice!.copyWith(
        ipAddresses: myIps,
        lastSeen: DateTime.now(),
      );

      final payload = '${AppConstants.broadcastMagic} ${jsonEncode(device.toJson())}';
      final bytes = utf8.encode(payload);

      // 1. Universal broadcast
      _senderSocket?.send(bytes, InternetAddress('255.255.255.255'), port);

      // 2. Specific subnet broadcasts for all active interfaces
      for (final ip in myIps) {
        final subnetBroadcast = NetworkInterfaceHelper.getSubnetBroadcast(ip);
        if (subnetBroadcast != '255.255.255.255') {
          _senderSocket?.send(bytes, InternetAddress(subnetBroadcast), port);
        }
      }

      // 3. Hotspot Probing: send unicast to default gateway (Phone hotspot AP)
      final gateway = await NetworkInterfaceHelper.getDefaultGatewayIPv4();
      if (gateway != null && !myIps.contains(gateway)) {
        try {
          _senderSocket?.send(bytes, InternetAddress(gateway), port);
        } catch (_) {}
      }
    } catch (e) {
      // Ignore broadcast errors
    }
  }

  /// Sends a direct unicast beacon to a specific peer IP/port (for hotspot & manual connect)
  Future<void> probeIp(String targetIp, [int targetPort = AppConstants.defaultDiscoveryPort]) async {
    if (_myDevice == null) return;

    final ownsSocket = _senderSocket == null;
    RawDatagramSocket? socket;
    try {
      final myIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
      final device = _myDevice!.copyWith(
        ipAddresses: myIps,
        lastSeen: DateTime.now(),
      );
      final payload = '${AppConstants.broadcastMagic} ${jsonEncode(device.toJson())}';
      final bytes = utf8.encode(payload);

      socket = _senderSocket ?? await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send(bytes, InternetAddress(targetIp), targetPort);
      AppLogger.info('Sent unicast discovery probe to $targetIp:$targetPort');
    } catch (e) {
      AppLogger.warning('Failed to probe $targetIp: $e');
    } finally {
      if (ownsSocket) {
        socket?.close();
      }
    }
  }

  Future<void> _sendUnicastBeacon(InternetAddress targetAddress, int targetPort) async {
    if (_senderSocket == null || _myDevice == null) return;
    try {
      final myIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
      final device = _myDevice!.copyWith(
        ipAddresses: myIps,
        lastSeen: DateTime.now(),
      );
      final payload = '${AppConstants.broadcastMagic} ${jsonEncode(device.toJson())}';
      final bytes = utf8.encode(payload);
      _senderSocket?.send(bytes, targetAddress, targetPort);
    } catch (_) {}
  }

  /// At most one unicast reply per peer per 10 seconds.
  final Map<String, DateTime> _lastReplyAt = {};

  void _replyToPeer(InternetAddress address) {
    final key = address.address;
    final now = DateTime.now();
    final last = _lastReplyAt[key];
    if (last != null && now.difference(last) < const Duration(seconds: 10)) {
      return;
    }
    _lastReplyAt[key] = now;
    unawaited(_sendUnicastBeacon(address, port));
  }

  @override
  Future<void> stopAdvertising() async {
    _isAdvertising = false;
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _senderSocket?.close();
    _senderSocket = null;
    AppLogger.info('LAN advertising stopped');
  }

  /// Broadcasts and unicasts a reverse connection signal burst to punch through VPN/Proxy firewalls
  Future<void> sendReverseConnectSignal(
    ReverseConnectSignal signal, {
    List<String>? targetIps,
  }) async {
    final ownsSocket = _senderSocket == null;
    RawDatagramSocket? socket;
    try {
      final payload = '${AppConstants.reverseConnectMagic} ${jsonEncode(signal.toJson())}';
      final bytes = utf8.encode(payload);

      socket = _senderSocket ?? await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      try {
        socket.broadcastEnabled = true;
      } catch (_) {}
      final myIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();

      // Burst of 4 transmissions spaced 60ms apart for packet loss resilience
      for (int i = 0; i < 4; i++) {
        // 1. Universal broadcast
        socket.send(bytes, InternetAddress('255.255.255.255'), port);

        // 2. Direct unicast to target device IPs
        if (targetIps != null) {
          for (final tip in targetIps) {
            try {
              socket.send(bytes, InternetAddress(tip), port);
            } catch (_) {}
          }
        }

        // 3. Subnet broadcasts
        for (final ip in myIps) {
          final sb = NetworkInterfaceHelper.getSubnetBroadcast(ip);
          if (sb != '255.255.255.255') {
            try {
              socket.send(bytes, InternetAddress(sb), port);
            } catch (_) {}
          }
        }

        if (i < 3) await Future.delayed(const Duration(milliseconds: 60));
      }
      AppLogger.info('Broadcasted ReverseConnectSignal burst for session ${signal.sessionId} to target ${signal.targetDeviceId}');
    } catch (e, st) {
      AppLogger.error('Failed to send reverse connect signal', e, st);
    } finally {
      if (ownsSocket) {
        socket?.close();
      }
    }
  }

  @override
  Future<void> dispose() async {
    await stopAdvertising();
    await stopDiscovery();
    await _devicesController.close();
    await _reverseConnectController.close();
  }
}
