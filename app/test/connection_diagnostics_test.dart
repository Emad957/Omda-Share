import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';
import 'package:omdashare/transports/web/web_transfer_server.dart';

void main() {
  late Directory tempDir;
  late Directory saveDirSender;
  late Directory saveDirReceiver;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_diag_test_');
    saveDirSender = Directory('${tempDir.path}/sender')..createSync();
    saveDirReceiver = Directory('${tempDir.path}/receiver')..createSync();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Pairing Ping/Pong probe and Port Reachability probe succeed over LAN', () async {
    final receiverTransport = LanTransport();
    final receiverDevice = DeviceInfo(
      id: 'receiver_device',
      name: 'Receiver PC',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );

    final receiverManager = TransferManager(
      transport: receiverTransport,
      myDevice: receiverDevice,
      saveDirectory: saveDirReceiver.path,
    );

    await receiverManager.startListening(port: 0);
    final receiverPort = receiverManager.boundPort!;

    // Start Web Server on ephemeral port as well
    final webServer = WebTransferServer(port: 0, saveDirectory: saveDirReceiver.path);
    await webServer.start([]);
    final webPort = webServer.activePort!;

    // Test 1: TCP Port 53318 Reachability
    final sw = Stopwatch()..start();
    final sock = await Socket.connect('127.0.0.1', receiverPort, timeout: const Duration(seconds: 2));
    sw.stop();
    expect(sock, isNotNull);
    await sock.close();

    // Test 2: Web Share Port 53319 Reachability (/ping)
    final httpClient = HttpClient();
    final req = await httpClient.getUrl(Uri.parse('http://127.0.0.1:$webPort/ping'));
    final resp = await req.close();
    expect(resp.statusCode, HttpStatus.ok);
    httpClient.close();

    // Clean up
    await webServer.stop();
    await receiverManager.dispose();
  });

  test('TransferManager watchdog cancels transfer if stalled before data transfer', () async {
    final senderTransport = LanTransport();
    final dummyTarget = DeviceInfo(
      id: 'unreachable_device',
      name: 'Unreachable Peer',
      deviceType: DeviceType.phone,
      ipAddresses: ['192.0.2.1'], // Test-Net IP guaranteed to not connect / drop
      port: 53318,
      os: 'android',
    );

    final senderManager = TransferManager(
      transport: senderTransport,
      myDevice: DeviceInfo(
        id: 'sender_device',
        name: 'Sender PC',
        deviceType: DeviceType.desktop,
        ipAddresses: ['127.0.0.1'],
        port: 0,
        os: 'windows',
      ),
      saveDirectory: saveDirSender.path,
    );

    final dummyFile = File('${tempDir.path}/test.txt')..writeAsStringSync('Hello');
    final metadata = [
      FileMetadata(
        id: 'f1',
        name: 'test.txt',
        size: await dummyFile.length(),
        localAbsolutePath: dummyFile.path,
      ),
    ];

    final sw = Stopwatch()..start();
    try {
      await senderManager.sendFiles(targetDevice: dummyTarget, files: metadata);
      fail('Should have failed');
    } catch (e) {
      sw.stop();
      // Verifies that it fails fast (within connection timeout / watchdog), NOT hanging forever!
      expect(sw.elapsed.inSeconds, lessThan(12));
      expect(senderManager.activeSession?.status, TransferStatus.failed);
      expect(senderManager.activeSession?.stage, TransferStage.failed);
    } finally {
      await senderManager.dispose();
    }
  });
}

