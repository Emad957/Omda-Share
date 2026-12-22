import 'dart:async';
import 'dart:typed_data';
import '../models/device_info.dart';
import '../models/transfer_session.dart';

abstract class TransportConnection {
  String get id;
  bool get isConnected;
  Stream<Uint8List> get incomingStream;
  Future<void> sendData(Uint8List data);
  Future<void> flush();
  Future<void> close();
}

abstract class TransferTransport {
  ConnectionType get type;
  int? get boundPort => null;

  /// Starts listening for inbound connections on the transport
  Future<void> startListening({
    required int port,
    required void Function(TransportConnection connection) onIncomingConnection,
  });

  /// Connects to a remote peer
  Future<TransportConnection> connect({
    required DeviceInfo targetDevice,
    int? customPort,
  });

  /// Establishes multiple parallel data connections to the target peer for high throughput
  Future<List<TransportConnection>> connectDataChannels({
    required DeviceInfo targetDevice,
    required int count,
    int? customPort,
  });

  /// Stops listening and tears down resources
  Future<void> stop();
}
