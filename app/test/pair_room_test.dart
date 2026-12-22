import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/controllers/transfer_controller.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/protocol_packet.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/services/history_service.dart';
import 'package:omdashare/services/media_discovery_service.dart';
import 'package:omdashare/services/settings_service.dart';
import 'package:omdashare/transports/lan/lan_discovery_service.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';
import 'package:omdashare/transports/lan/network_interface_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late Directory saveDirA;
  late Directory saveDirB;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_pair_room_test_');
    saveDirA = Directory('${tempDir.path}/a')..createSync();
    saveDirB = Directory('${tempDir.path}/b')..createSync();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('DeviceInfo serializes wifiBand and detects 2.4GHz correctly', () {
    final phone24 = DeviceInfo(
      id: 'p1',
      name: 'Phone 2.4',
      deviceType: DeviceType.phone,
      ipAddresses: ['192.168.1.10'],
      port: 53318,
      os: 'android',
      supports5Ghz: true,
      wifiBand: '2.4GHz',
    );
    final decoded = DeviceInfo.fromJson(phone24.toJson());
    expect(decoded.wifiBand, '2.4GHz');
    expect(decoded.isOn24Ghz, isTrue);

    final phone5 = decoded.copyWith(wifiBand: '5GHz');
    expect(phone5.isOn24Ghz, isFalse);
  });

  test('Pair room handshake, auto-accept transfer, and disconnect work end-to-end', () async {
    final transportA = LanTransport();
    final transportB = LanTransport();

    DeviceInfo? establishedPeerOnB;
    String? receivedCodeOnB;
    String? disconnectedPeerOnB;
    bool approvalPromptCalledOnB = false;

    final deviceA = DeviceInfo(
      id: 'dev_a',
      name: 'Phone A',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'android',
    );
    final deviceB = DeviceInfo(
      id: 'dev_b',
      name: 'Phone B',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'android',
    );

    final managerA = TransferManager(
      transport: transportA,
      myDevice: deviceA,
      saveDirectory: saveDirA.path,
    );

    final establishedCompleter = Completer<void>();
    final disconnectCompleter = Completer<void>();

    late final TransferManager managerB;
    managerB = TransferManager(
      transport: transportB,
      myDevice: deviceB,
      saveDirectory: saveDirB.path,
      onApprovalRequired: (manifest) async {
        approvalPromptCalledOnB = true;
        return true;
      },
      onPairRoomRequested: (peer, code) async {
        receivedCodeOnB = code;
        return true;
      },
      onPairRoomEstablished: (peer) {
        establishedPeerOnB = peer;
        managerB.activePairedPeerId = peer.id;
        if (!establishedCompleter.isCompleted) establishedCompleter.complete();
      },
      onPairRoomDisconnected: (peerId) {
        disconnectedPeerOnB = peerId;
        if (!disconnectCompleter.isCompleted) disconnectCompleter.complete();
      },
    );

    await managerA.startListening(port: 0);
    await managerB.startListening(port: 0);

    final targetB = deviceB.copyWith(port: managerB.boundPort!);
    final pairedB = await managerA.requestPairRoom(
      targetDevice: targetB,
      code: '482910',
      localIp: '127.0.0.1',
    );

    await establishedCompleter.future.timeout(const Duration(seconds: 5));
    expect(pairedB, isNotNull);
    expect(pairedB!.id, 'dev_b');
    expect(receivedCodeOnB, '482910');
    expect(establishedPeerOnB?.id, 'dev_a');

    // Inside paired room, transfers from A to B auto-accept without prompting
    final sampleFile = File('${tempDir.path}/hello.txt');
    await sampleFile.writeAsString('Hello paired room!');
    final meta = FileMetadata(
      id: 'f1',
      name: 'hello.txt',
      size: await sampleFile.length(),
      mimeType: 'text/plain',
      localAbsolutePath: sampleFile.path,
    );

    final session = await managerA.sendFiles(
      targetDevice: targetB,
      files: [meta],
      parallelStreams: 2,
    );
    expect(session.status, TransferStatus.completed);
    expect(approvalPromptCalledOnB, isFalse);

    // Leaving room notifies peer
    await managerA.sendPairRoomDisconnect(targetB);
    await disconnectCompleter.future.timeout(const Duration(seconds: 5));
    expect(disconnectedPeerOnB, 'dev_a');

    await managerA.dispose();
    await managerB.dispose();
  });

  test('Contact vCard export and TCP keepAlive peer discovery work', () async {
    final contact = DiscoveredContactItem(
      id: 'c1',
      name: 'Ahmed Ali',
      phones: ['+201001234567'],
    );
    final duplicateNameContact = DiscoveredContactItem(
      id: 'c2',
      name: 'Ahmed Ali',
      phones: ['+201009998887'],
    );
    final vcfMeta = contact.toVcfFileMetadata();
    final vcfMeta2 = duplicateNameContact.toVcfFileMetadata();
    expect(vcfMeta.name, 'Ahmed Ali.vcf');
    expect(vcfMeta2.name, 'Ahmed Ali.vcf');
    expect(vcfMeta.localAbsolutePath, isNot(equals(vcfMeta2.localAbsolutePath)));
    final vcfText = await File(vcfMeta.localAbsolutePath!).readAsString();
    expect(vcfText, contains('BEGIN:VCARD'));
    expect(vcfText, contains('FN:Ahmed Ali'));
    expect(vcfText, contains('+201001234567'));

    final discovery = LanDiscoveryService(port: 0);
    final peerCompleter = Completer<DeviceInfo>();
    final transport = LanTransport();
    final pcDevice = DeviceInfo(
      id: 'pc_1',
      name: 'Windows PC',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );
    final manager = TransferManager(
      transport: transport,
      myDevice: pcDevice,
      saveDirectory: saveDirA.path,
      onPeerDiscovered: (peer) {
        discovery.registerExternalPeer(peer);
        if (!peerCompleter.isCompleted) peerCompleter.complete(peer);
      },
    );
    await manager.startListening(port: 0);

    final phoneDevice = DeviceInfo(
      id: 'phone_1',
      name: 'Android Phone',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 53318,
      os: 'android',
      supports5Ghz: true,
      wifiBand: '2.4GHz',
    );

    final sock = await Socket.connect('127.0.0.1', manager.boundPort!);
    final pkt = ProtocolPacket.fromJson(PacketType.keepAlive, {
      'deviceId': phoneDevice.id,
      'deviceName': phoneDevice.name,
      'device': phoneDevice.toJson(),
    });
    sock.add(pkt.toBytes());
    await sock.flush();

    final discovered = await peerCompleter.future.timeout(const Duration(seconds: 3));
    expect(discovered.id, 'phone_1');
    expect(discovery.currentDevices.any((d) => d.id == 'phone_1'), isTrue);

    await sock.close();
    await manager.dispose();
    await discovery.dispose();
  });

  test('HistoryService groups transfers from same paired session and separates distinct sessions', () async {
    SharedPreferences.setMockInitialValues({});
    final historyService = HistoryService();

    await historyService.addEntry(HistoryItem(
      id: 'h1',
      sessionId: 's1',
      pairSessionId: 'room_1',
      peerName: 'Galaxy S24',
      peerDeviceType: 'phone',
      isSender: true,
      fileCount: 1,
      totalBytes: 1000,
      timestamp: DateTime(2026, 12, 8, 14, 0),
      fileNames: ['photo.jpg'],
      filePaths: ['/tmp/photo.jpg'],
      status: 'completed',
    ));

    await historyService.addEntry(HistoryItem(
      id: 'h2',
      sessionId: 's2',
      pairSessionId: 'room_1',
      peerName: 'Galaxy S24',
      peerDeviceType: 'phone',
      isSender: false,
      fileCount: 2,
      totalBytes: 3000,
      timestamp: DateTime(2026, 12, 8, 14, 2),
      fileNames: ['a.pdf', 'b.pdf'],
      filePaths: ['/tmp/a.pdf', '/tmp/b.pdf'],
      status: 'completed',
    ));

    await historyService.addEntry(HistoryItem(
      id: 'h3',
      sessionId: 's3',
      pairSessionId: 'room_2',
      peerName: 'Galaxy S24',
      peerDeviceType: 'phone',
      isSender: true,
      fileCount: 1,
      totalBytes: 500,
      timestamp: DateTime(2026, 12, 8, 18, 0),
      fileNames: ['later.txt'],
      filePaths: ['/tmp/later.txt'],
      status: 'completed',
    ));

    final entries = await historyService.getHistory();
    expect(entries.length, 2);
    expect(entries[0].pairSessionId, 'room_2');
    expect(entries[0].fileCount, 1);

    final room1 = entries[1];
    expect(room1.pairSessionId, 'room_1');
    expect(room1.fileCount, 3);
    expect(room1.totalBytes, 4000);
    expect(room1.hasSentFiles, isTrue);
    expect(room1.hasReceivedFiles, isTrue);
    expect(room1.files.length, 3);
    expect(room1.resolvedDeviceType, DeviceType.phone);

    // Concurrent duplicate emissions for the same sessionId must be ignored.
    await Future.wait([
      for (var n = 0; n < 3; n++)
        historyService.addEntry(HistoryItem(
          id: 'dup_$n',
          sessionId: 's_dup',
          pairSessionId: 'room_1',
          peerName: 'Galaxy S24',
          peerDeviceType: 'phone',
          isSender: true,
          fileCount: 3,
          totalBytes: 300,
          timestamp: DateTime(2026, 12, 8, 19, 0),
          fileNames: ['1.jpg', '2.jpg', '3.jpg'],
          filePaths: ['/tmp/1.jpg', '/tmp/2.jpg', '/tmp/3.jpg'],
          status: 'completed',
        )),
    ]);

    final afterDup = await historyService.getHistory();
    final updatedRoom1 =
        afterDup.firstWhere((e) => e.pairSessionId == 'room_1');
    expect(updatedRoom1.fileCount, 6);
    expect(updatedRoom1.totalBytes, 4300);
    expect(updatedRoom1.files.length, 6);
  });

  test('prioritizeTargetIps puts matching LAN /24 before virtual ICS subnets', () {
    final ordered = NetworkInterfaceHelper.prioritizeTargetIps(
      ['192.168.173.1', '192.168.137.1', '192.168.1.2'],
      ['192.168.1.5'],
    );
    expect(ordered.first, '192.168.1.2');
    expect(ordered.sublist(1), containsAll(['192.168.173.1', '192.168.137.1']));
  });

  test('shouldOffer5GhzUpgrade stays false if peer lacks 5GHz or already uses Direct IP', () async {
    final controller = TransferController(settingsService: SettingsService());
    final tabletNo5Ghz = DeviceInfo(
      id: 'tab_1',
      name: 'samsung SM-T585',
      deviceType: DeviceType.tablet,
      ipAddresses: ['192.168.1.10'],
      port: 53318,
      os: 'android',
      supports5Ghz: false,
      wifiBand: '2.4GHz',
    );
    expect(await controller.shouldOffer5GhzUpgrade(tabletNo5Ghz), isFalse);

    final alreadyDirect = DeviceInfo(
      id: 'phone_direct',
      name: 'Redmi Note 9S',
      deviceType: DeviceType.phone,
      ipAddresses: ['192.168.49.1'],
      port: 53318,
      os: 'android',
      supports5Ghz: true,
      wifiBand: '2.4GHz',
    );
    expect(await controller.shouldOffer5GhzUpgrade(alreadyDirect), isFalse);
  });
}
