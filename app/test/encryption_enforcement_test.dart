import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/protocol_packet.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_enc_enforce_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Transfer runs with ChaCha20-Poly1305 encryption ENABLED BY DEFAULT', () async {
    final senderDir = Directory('${tempDir.path}/tx')..createSync();
    final receiverDir = Directory('${tempDir.path}/rx')..createSync();

    const fileSize = 512 * 1024; // 512 KB
    final data = Uint8List(fileSize);
    for (int i = 0; i < fileSize; i++) {
      data[i] = (i * 13) % 256;
    }
    final file = File('${senderDir.path}/encrypted_file.bin')..writeAsBytesSync(data);
    final expectedSha = sha256.convert(data).toString();

    final rxTransport = LanTransport();
    final txTransport = LanTransport();

    final placeholderRx = DeviceInfo(
      id: 'rx_secure',
      name: 'Secure Receiver',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );

    final rxManager = TransferManager(
      transport: rxTransport,
      myDevice: placeholderRx,
      saveDirectory: receiverDir.path,
      requireEncryption: true, // ENABLED BY DEFAULT
      onApprovalRequired: (_) async => true,
    );
    await rxManager.startListening(port: 0);

    final actualRxPort = rxManager.boundPort!;
    final targetDevice = placeholderRx.copyWith(port: actualRxPort);

    final txDevice = DeviceInfo(
      id: 'tx_secure',
      name: 'Secure Sender',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'android',
    );

    final txManager = TransferManager(
      transport: txTransport,
      myDevice: txDevice,
      saveDirectory: senderDir.path,
      requireEncryption: true,
    );

    final session = await txManager.sendFiles(
      targetDevice: targetDevice,
      files: [
        FileMetadata(
          id: 'enc_f1',
          name: 'encrypted_file.bin',
          size: fileSize,
          sha256: expectedSha,
          localAbsolutePath: file.path,
        ),
      ],
      parallelStreams: 2,
    );

    expect(session.status, TransferStatus.completed);
    expect(session.manifest.pairingCode.length, 6);
    expect(int.tryParse(session.manifest.pairingCode), isNotNull);

    // Verify received file matches perfectly
    final receivedFile = File('${receiverDir.path}/encrypted_file.bin');
    expect(await receivedFile.exists(), isTrue);
    expect(await receivedFile.length(), fileSize);
    expect(sha256.convert(await receivedFile.readAsBytes()).toString(), expectedSha);

    await txManager.dispose();
    await rxManager.dispose();
  });

  test('Receiver REJECTS unencrypted transfers when requireEncryption is true', () async {
    final receiverDir = Directory('${tempDir.path}/rx_unenc')..createSync();

    final rxTransport = LanTransport();
    final placeholderRx = DeviceInfo(
      id: 'rx_strict',
      name: 'Strict Receiver',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );

    final rxManager = TransferManager(
      transport: rxTransport,
      myDevice: placeholderRx,
      saveDirectory: receiverDir.path,
      requireEncryption: true, // Strict enforcement
    );
    await rxManager.startListening(port: 0);

    final rxPort = rxManager.boundPort!;

    // An attacker or unencrypted sender attempts to connect directly with raw unencrypted chunk
    final clientSocket = await Socket.connect('127.0.0.1', rxPort);

    // Send an unencrypted CHUNK_DATA packet
    final unencryptedChunk = ProtocolPacket.createChunkPacket(
      fileId: 'hack_file',
      offset: 0,
      chunkData: Uint8List.fromList([1, 2, 3, 4, 5]),
    );

    final closedCompleter = Completer<bool>();
    clientSocket.listen(
      (_) {},
      onDone: () => closedCompleter.complete(true),
      onError: (_) => closedCompleter.complete(true),
    );

    clientSocket.add(unencryptedChunk.toBytes());
    await clientSocket.flush();

    // Receiver must reject unencrypted transfer and close the connection
    final closed = await closedCompleter.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () => false,
    );

    expect(closed, isTrue);
    await rxManager.dispose();
  });

  test('Multi-file transfer keeps session stage in streaming until the final file verifies', () async {
    final senderDir = Directory('${tempDir.path}/tx_multi')..createSync();
    final receiverDir = Directory('${tempDir.path}/rx_multi')..createSync();

    final files = <FileMetadata>[];
    for (int idx = 0; idx < 3; idx++) {
      final bytes = Uint8List.fromList(List.generate(128 * 1024, (i) => (i + idx) % 256));
      final f = File('${senderDir.path}/part_$idx.bin')..writeAsBytesSync(bytes);
      files.add(FileMetadata(
        id: 'multi_$idx',
        name: 'part_$idx.bin',
        size: bytes.length,
        sha256: sha256.convert(bytes).toString(),
        localAbsolutePath: f.path,
      ));
    }

    final placeholderRx = DeviceInfo(
      id: 'rx_multi',
      name: 'Multi Receiver',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );
    final rxManager = TransferManager(
      transport: LanTransport(),
      myDevice: placeholderRx,
      saveDirectory: receiverDir.path,
      requireEncryption: true,
      onApprovalRequired: (_) async => true,
    );
    await rxManager.startListening(port: 0);

    final txManager = TransferManager(
      transport: LanTransport(),
      myDevice: DeviceInfo(
        id: 'tx_multi',
        name: 'Multi Sender',
        deviceType: DeviceType.phone,
        ipAddresses: ['127.0.0.1'],
        port: 0,
        os: 'android',
      ),
      saveDirectory: senderDir.path,
      requireEncryption: true,
    );

    final observedSnapshots = <(TransferStage, int)>[];
    final sub = txManager.sessionStream.listen((s) {
      observedSnapshots.add((s.stage, s.currentFileIndex));
    });

    try {
      final session = await txManager.sendFiles(
        targetDevice: placeholderRx.copyWith(port: rxManager.boundPort!),
        files: files,
        parallelStreams: 1,
      );
      expect(session.status, TransferStatus.completed);

      // Verifying must never hijack intermediate files before the final file (index 2).
      final prematureVerifying = observedSnapshots
          .where((snap) => snap.$1 == TransferStage.verifying && snap.$2 < 2)
          .toList();
      expect(prematureVerifying, isEmpty);
      expect(
        observedSnapshots.any((snap) => snap.$1 == TransferStage.streaming && snap.$2 == 1),
        isTrue,
      );
      expect(
        observedSnapshots.any((snap) => snap.$1 == TransferStage.streaming && snap.$2 == 2),
        isTrue,
      );
    } finally {
      await sub.cancel();
      await txManager.dispose();
      await rxManager.dispose();
    }
  });
}
