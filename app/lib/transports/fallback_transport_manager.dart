import 'dart:async';
import '../core/logger.dart';
import '../domain/models/device_info.dart';
import '../domain/models/transfer_session.dart';
import '../domain/transports/transfer_transport.dart';
import 'lan/lan_transport.dart';

class FallbackTransportManager {
  final LanTransport lanTransport = LanTransport();

  ConnectionType _activeType = ConnectionType.lan;
  ConnectionType get activeType => _activeType;

  /// Connects to [targetDevice] over direct high-speed LAN transport.
  Future<ConnectionResult> connectFastest({
    required DeviceInfo targetDevice,
    int? customPort,
  }) async {
    try {
      AppLogger.info('Attempting fast LAN connection to ${targetDevice.name}');
      final conn = await lanTransport
          .connect(targetDevice: targetDevice, customPort: customPort)
          .timeout(const Duration(seconds: 4));

      _activeType = ConnectionType.lan;
      return ConnectionResult(
        connection: conn,
        type: ConnectionType.lan,
        transport: lanTransport,
      );
    } catch (e) {
      AppLogger.info('Initial LAN attempt timed out: $e. Retrying...');
    }

    final conn = await lanTransport.connect(targetDevice: targetDevice, customPort: customPort);
    _activeType = ConnectionType.lan;
    return ConnectionResult(
      connection: conn,
      type: ConnectionType.lan,
      transport: lanTransport,
    );
  }

  Future<void> dispose() async {
    await lanTransport.stop();
  }
}

class ConnectionResult {
  final TransportConnection connection;
  final ConnectionType type;
  final TransferTransport transport;

  ConnectionResult({
    required this.connection,
    required this.type,
    required this.transport,
  });
}
