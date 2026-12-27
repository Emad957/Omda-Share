import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/protocol_packet.dart';
import 'package:omdashare/domain/transports/transfer_transport.dart';
import 'package:omdashare/engine/chunk_receiver.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';
import 'package:path/path.dart' as p;

class _FakeConn implements TransportConnection {
  @override
  final String id;
  bool closed = false;
  final StreamController<Uint8List> _ctrl = StreamController<Uint8List>.broadcast();

  _FakeConn(this.id);

  @override
  bool get isConnected => !closed;

  @override
  Stream<Uint8List> get incomingStream => _ctrl.stream;

  void emit(Uint8List data) {
    if (!_ctrl.isClosed) _ctrl.add(data);
  }

  @override
  Future<void> sendData(Uint8List data) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {
    closed = true;
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

void main() {
  test('registerStandbyConnection does not close an active promoted control channel', () async {
    final manager = TransferManager(
      transport: LanTransport(),
      myDevice: DeviceInfo(
        id: 'me',
        name: 'Me',
        deviceType: DeviceType.phone,
        ipAddresses: const ['127.0.0.1'],
        port: 0,
        os: 'android',
      ),
      saveDirectory: Directory.systemTemp.path,
      requireEncryption: false,
      onApprovalRequired: (_) async => false,
    );

    final controlConn = _FakeConn('standby_promoted_to_ctrl');
    manager.registerStandbyConnection('peer_1', controlConn);
    await manager.handleInboundConnection(controlConn);

    // Promote controlConn via handshakeRequest (waiting on manifestRequest).
    controlConn.emit(
      ProtocolPacket.fromJson(PacketType.handshakeRequest, {
        'sessionId': 'sess_1',
        'senderDevice': {
          'id': 'peer_1',
          'name': 'PC',
          'deviceType': 'desktop',
          'ipAddresses': ['127.0.0.1'],
          'port': 53318,
          'os': 'windows',
        },
      }).toBytes(),
    );
    await Future.delayed(const Duration(milliseconds: 50));

    // A replacement standby socket arrives from the same peer mid-transfer.
    final replacementStandby = _FakeConn('new_standby');
    manager.registerStandbyConnection('peer_1', replacementStandby);

    expect(controlConn.closed, isFalse);
    expect(replacementStandby.closed, isFalse);
    expect(manager.hasStandbyConnection('peer_1'), isTrue);

    // Let _handleInboundHandshake finish cleanly instead of throwing on close().
    controlConn.emit(
      ProtocolPacket.fromJson(PacketType.manifestRequest, {
        'sessionId': 'sess_1',
        'senderDevice': {
          'id': 'peer_1',
          'name': 'PC',
          'deviceType': 'desktop',
          'ipAddresses': ['127.0.0.1'],
          'port': 53318,
          'os': 'windows',
        },
        'files': [],
        'pairingCode': '123456',
      }).toBytes(),
    );
    await Future.delayed(const Duration(milliseconds: 50));
    await controlConn.close();
    manager.dispose();
  });

  test('registerStandbyConnection replaces idle standby without breaking unrelated peer', () {
    final manager = TransferManager(
      transport: LanTransport(),
      myDevice: DeviceInfo(
        id: 'me',
        name: 'Me',
        deviceType: DeviceType.phone,
        ipAddresses: const ['127.0.0.1'],
        port: 0,
        os: 'android',
      ),
      saveDirectory: Directory.systemTemp.path,
    );

    final oldStandby = _FakeConn('old');
    final newStandby = _FakeConn('new');
    manager.registerStandbyConnection('peer_1', oldStandby);
    expect(oldStandby.closed, isFalse);

    manager.registerStandbyConnection('peer_1', newStandby);
    expect(oldStandby.closed, isTrue);
    expect(newStandby.closed, isFalse);
    expect(manager.hasStandbyConnection('peer_1'), isTrue);
    manager.dispose();
  });

  test('ChunkReceiver.abort deletes sparse parallel .part files but keeps sequential resumes', () async {
    final tmp = await Directory.systemTemp.createTemp('omda_sparse_test_');
    try {
      final sparsePath = p.join(tmp.path, 'sparse.bin');
      final sparseReceiver = ChunkReceiver(destinationPath: sparsePath, expectedSize: 100);
      await sparseReceiver.open();
      await sparseReceiver.writeChunk(offset: 50, data: Uint8List(10));
      await sparseReceiver.abort();
      expect(await File('$sparsePath.part').exists(), isFalse);

      final seqPath = p.join(tmp.path, 'seq.bin');
      final seqReceiver = ChunkReceiver(destinationPath: seqPath, expectedSize: 100);
      await seqReceiver.open();
      await seqReceiver.writeChunk(offset: 0, data: Uint8List(10));
      await seqReceiver.abort();
      expect(await File('$seqPath.part').exists(), isTrue);
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
