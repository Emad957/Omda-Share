import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../../core/logger.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/transfer_session.dart';
import '../../domain/transports/transfer_transport.dart';
import 'network_interface_helper.dart';

class LanSocketConnection implements TransportConnection {
  final String _id;
  final Socket _socket;
  final StreamController<Uint8List> _incomingController = StreamController<Uint8List>.broadcast();
  late final StreamSubscription _socketSub;
  bool _isClosed = false;

  LanSocketConnection(this._id, this._socket) {
    try {
      _socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (e) {
      AppLogger.warning('Could not set tcpNoDelay on socket: $e');
    }

    _socketSub = _socket.listen(
      (data) {
        if (!_incomingController.isClosed) {
          _incomingController.add(data);
        }
      },
      onError: (err, st) {
        if (_isClosed) return;
        AppLogger.error('Socket error on connection $_id', err, st);
        close(force: true);
      },
      onDone: () {
        AppLogger.info('Socket connection $_id received onDone from remote peer');
        close();
      },
      cancelOnError: true,
    );
  }

  @override
  String get id => _id;

  @override
  bool get isConnected => !_isClosed;

  @override
  Stream<Uint8List> get incomingStream => _incomingController.stream;

  /// The remote IPv4 address of the connected peer.
  String get remoteAddress => _socket.remoteAddress.address;

  /// The remote TCP port of the connected peer.
  int get remotePort => _socket.remotePort;

  /// Bytes handed to the socket but not yet flushed. Once this threshold (4MB)
  /// is reached, we flush to keep the TCP pipeline continuously moving without
  /// buffering large chunks in memory or stalling the transmission rate.
  static const int _flushThresholdBytes = 4 * 1024 * 1024;
  int _unflushedBytes = 0;

  @override
  Future<void> sendData(Uint8List data) async {
    if (_isClosed) throw StateError('Cannot send data over closed socket $_id');
    _socket.add(data);
    _unflushedBytes += data.length;
    if (_unflushedBytes >= _flushThresholdBytes) {
      await flush();
    }
  }

  @override
  Future<void> flush() async {
    if (!_isClosed) {
      _unflushedBytes = 0;
      await _socket.flush();
    }
  }

  @override
  Future<void> close({bool force = false}) async {
    if (_isClosed) return;
    _isClosed = true;
    try {
      await _socketSub.cancel();
      if (!force) {
        try {
          await _socket.flush();
        } catch (_) {}
        try {
          await _socket.close();
        } catch (_) {}
      }
      _socket.destroy();
    } catch (e) {
      AppLogger.warning('Exception while closing socket $_id: $e');
    }
    if (!_incomingController.isClosed) {
      await _incomingController.close();
    }
    AppLogger.info('Socket connection $_id closed');
  }
}

class LanTransport implements TransferTransport {
  ServerSocket? _serverSocket;
  int _connectionCounter = 0;

  @override
  int? get boundPort => _serverSocket?.port;

  @override
  ConnectionType get type => ConnectionType.lan;

  @override
  Future<void> startListening({
    required int port,
    required void Function(TransportConnection connection) onIncomingConnection,
  }) async {
    await stop();
    AppLogger.info('Starting LAN TCP transfer listener on 0.0.0.0:$port...');

    try {
      _serverSocket = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
      AppLogger.info('LAN TCP transfer listener successfully bound to 0.0.0.0:${_serverSocket!.port}');

      _serverSocket?.listen(
        (socket) {
          final remote = '${socket.remoteAddress.address}:${socket.remotePort}';
          final connId = 'inbound_${++_connectionCounter}_$remote';
          AppLogger.info('Accepted new inbound TCP socket from $remote (id: $connId)');
          final connection = LanSocketConnection(connId, socket);
          onIncomingConnection(connection);
        },
        onError: (err, st) {
          AppLogger.error('ServerSocket listener error on port $port', err, st);
        },
        onDone: () {
          AppLogger.info('ServerSocket on port $port closed');
        },
      );
    } catch (e, st) {
      AppLogger.error('Failed to bind LAN ServerSocket on 0.0.0.0:$port', e, st);
      rethrow;
    }
  }

  @override
  Future<TransportConnection> connect({
    required DeviceInfo targetDevice,
    int? customPort,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final port = customPort ?? targetDevice.port;
    final rawIps = targetDevice.ipAddresses.isNotEmpty
        ? targetDevice.ipAddresses
        : ['127.0.0.1'];
    final localIps = await NetworkInterfaceHelper.getLocalIPv4Addresses();
    final ips = NetworkInterfaceHelper.prioritizeTargetIps(rawIps, localIps);

    Exception? lastError;
    for (final ip in ips) {
      final parts = ip.split('.');
      final subnetPrefix =
          parts.length == 4 ? '${parts[0]}.${parts[1]}.${parts[2]}.' : '';
      final matchingLocalIp = localIps.firstWhere(
        (local) => subnetPrefix.isNotEmpty && local.startsWith(subnetPrefix),
        orElse: () => '',
      );
      final isDirectLinkTarget =
          ip.startsWith('192.168.49.') || ip.startsWith('192.168.43.');

      // For silent p2p0 / hotspot links while wlan0 stays connected to the router,
      // bind directly to the local 192.168.49.x / .43.x address on the FIRST attempt
      // instead of wasting 2.5s timing out on the default router interface.
      if (isDirectLinkTarget &&
          matchingLocalIp.isNotEmpty &&
          matchingLocalIp != ip &&
          matchingLocalIp != '127.0.0.1') {
        try {
          AppLogger.info(
            'Connecting TCP socket to $ip:$port via direct interface $matchingLocalIp (timeout: ${timeout.inMilliseconds}ms)...',
          );
          final socket = await Socket.connect(
            ip,
            port,
            sourceAddress: matchingLocalIp,
            timeout: timeout,
          );
          final connId = 'outbound_${++_connectionCounter}_${ip}_via_$matchingLocalIp';
          AppLogger.info(
            'Successfully established TCP socket to $ip:$port using interface $matchingLocalIp (connId: $connId)',
          );
          return LanSocketConnection(connId, socket);
        } catch (e) {
          lastError = Exception('TCP connect to $ip:$port via $matchingLocalIp failed: $e');
          AppLogger.warning('Direct source-bound connect to $ip:$port failed: $e. Retrying unbound...');
        }
      }

      try {
        AppLogger.info('Connecting TCP socket to $ip:$port (timeout: ${timeout.inMilliseconds}ms)...');
        final socket = await Socket.connect(
          ip,
          port,
          timeout: timeout,
        );
        final connId = 'outbound_${++_connectionCounter}_$ip';
        AppLogger.info('Successfully established TCP socket to $ip:$port (connId: $connId)');
        return LanSocketConnection(connId, socket);
      } catch (e) {
        lastError = Exception('TCP connect to $ip:$port failed: $e');

        // Only burn an extra source-bound retry if we actually share a /24
        // subnet (VPN/p2p0/wlan0 conflict) or there are no other IPs to try.
        final fallbackIp = matchingLocalIp.isNotEmpty
            ? matchingLocalIp
            : (ips.length == 1
                ? localIps.firstWhere(
                    (local) =>
                        local.startsWith('192.168.') ||
                        local.startsWith('10.') ||
                        local.startsWith('172.'),
                    orElse: () => '',
                  )
                : '');

        if (!isDirectLinkTarget &&
            fallbackIp.isNotEmpty &&
            fallbackIp != ip &&
            fallbackIp != '127.0.0.1') {
          AppLogger.warning('Direct TCP connect to $ip:$port failed: $e. Retrying with explicit physical source interface...');
          try {
            final socket = await Socket.connect(
              ip,
              port,
              sourceAddress: fallbackIp,
              timeout: const Duration(seconds: 2),
            );
            final connId = 'outbound_${++_connectionCounter}_${ip}_via_$fallbackIp';
            AppLogger.info('Successfully established TCP socket to $ip:$port using physical interface $fallbackIp (connId: $connId)');
            return LanSocketConnection(connId, socket);
          } catch (e2) {
            AppLogger.error('Physical interface retry to $ip:$port also failed: $e2');
          }
        } else {
          AppLogger.warning('Direct TCP connect to $ip:$port failed: $e');
        }
      }
    }

    throw lastError ?? Exception('Could not connect to any IP of ${targetDevice.name} (${ips.join(', ')}:$port). Check Windows Firewall rule or AP isolation.');
  }

  @override
  Future<List<TransportConnection>> connectDataChannels({
    required DeviceInfo targetDevice,
    required int count,
    int? customPort,
  }) async {
    // Open the extra streams in parallel: on phones a sequential handshake can
    // add noticeable delay before the first byte starts flowing.
    final results = await Future.wait(
      List.generate(count, (i) async {
        try {
          return await connect(
            targetDevice: targetDevice,
            customPort: customPort,
            timeout: const Duration(milliseconds: 2000),
          );
        } catch (e) {
          AppLogger.warning('Could not open data channel #$i: $e');
          return null;
        }
      }),
    );

    final connections =
        results.whereType<TransportConnection>().toList(growable: false);

    if (connections.isEmpty) {
      throw Exception(
        'Could not open any data channel to ${targetDevice.name} '
        '(${targetDevice.ipAddresses.join(', ')}).',
      );
    }
    return connections;
  }

  @override
  Future<void> stop() async {
    if (_serverSocket != null) {
      try {
        await _serverSocket?.close();
      } catch (e) {
        AppLogger.warning('Error closing ServerSocket: $e');
      }
      _serverSocket = null;
      AppLogger.info('LAN TCP listener stopped');
    }
  }
}
