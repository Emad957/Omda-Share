import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/reverse_connect_signal.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_folder_rev_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Folder transfer preserves root folder name and all subdirectories hierarchy', () async {
    final senderDir = Directory('${tempDir.path}/tx')..createSync();
    final receiverDir = Directory('${tempDir.path}/rx')..createSync();

    // Create a mock folder to send: MyProject with nested subfolders
    final myProjectDir = Directory('${senderDir.path}/MyProject')..createSync();
    final subDir = Directory('${myProjectDir.path}/src/utils')..createSync(recursive: true);
    final assetsDir = Directory('${myProjectDir.path}/assets/images')..createSync(recursive: true);

    File('${myProjectDir.path}/README.md')..writeAsStringSync('Hello OmdaShare');
    File('${subDir.path}/helper.dart')..writeAsStringSync('void help() {}');
    File('${assetsDir.path}/logo.png')..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4]));

    // Emulate the folder picker logic
    final rootPath = p.normalize(myProjectDir.path);
    final folderName = p.basename(rootPath.trim().replaceAll(RegExp(r'[/\\]+$'), ''));
    expect(folderName, 'MyProject');

    final entities = myProjectDir.listSync(recursive: true, followLinks: false);
    final fileMetas = <FileMetadata>[];

    for (final entity in entities) {
      if (entity is File) {
        final fullPath = p.normalize(entity.path);
        final relInside = p.relative(fullPath, from: rootPath).replaceAll('\\', '/');
        final relPath = '$folderName/$relInside';
        final size = await entity.length();

        fileMetas.add(FileMetadata(
          id: 'file_${fileMetas.length}',
          name: p.basename(fullPath),
          relativePath: relPath,
          size: size,
          localAbsolutePath: fullPath,
        ));
      }
    }

    expect(fileMetas.length, 3);
    expect(fileMetas.map((m) => m.relativePath), containsAll([
      'MyProject/README.md',
      'MyProject/src/utils/helper.dart',
      'MyProject/assets/images/logo.png',
    ]));

    // Execute transfer over local loopback
    final rxTransport = LanTransport();
    final txTransport = LanTransport();

    final rxDevice = DeviceInfo(
      id: 'rx_device',
      name: 'Phone Receiver',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'android',
    );

    final rxManager = TransferManager(
      transport: rxTransport,
      myDevice: rxDevice,
      saveDirectory: receiverDir.path,
      onApprovalRequired: (_) async => true,
    );
    await rxManager.startListening(port: 0);

    final actualRxPort = rxManager.boundPort!;
    final targetDevice = rxDevice.copyWith(port: actualRxPort);

    final txDevice = DeviceInfo(
      id: 'tx_device',
      name: 'PC Sender',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );

    final txManager = TransferManager(
      transport: txTransport,
      myDevice: txDevice,
      saveDirectory: senderDir.path,
    );

    final session = await txManager.sendFiles(
      targetDevice: targetDevice,
      files: fileMetas,
      parallelStreams: 1,
    );

    expect(session.status, TransferStatus.completed);

    // Verify receiver recreated the entire folder tree exactly
    final rxReadme = File(p.join(receiverDir.path, 'MyProject', 'README.md'));
    final rxHelper = File(p.join(receiverDir.path, 'MyProject', 'src', 'utils', 'helper.dart'));
    final rxLogo = File(p.join(receiverDir.path, 'MyProject', 'assets', 'images', 'logo.png'));

    expect(await rxReadme.exists(), isTrue, reason: 'Root folder MyProject/README.md must exist');
    expect(await rxHelper.exists(), isTrue, reason: 'Nested folder MyProject/src/utils/helper.dart must exist');
    expect(await rxLogo.exists(), isTrue, reason: 'Assets folder MyProject/assets/images/logo.png must exist');

    expect(await rxReadme.readAsString(), 'Hello OmdaShare');
    expect(await rxHelper.readAsString(), 'void help() {}');
    expect(await rxLogo.readAsBytes(), Uint8List.fromList([1, 2, 3, 4]));

    await txManager.dispose();
    await rxManager.dispose();
  });

  test('Reverse Connection Fallback successfully transfers files when direct TCP is blocked (Proxy/VPN bypass)', () async {
    final senderDir = Directory('${tempDir.path}/tx_rev')..createSync();
    final receiverDir = Directory('${tempDir.path}/rx_rev')..createSync();

    final testFile = File('${senderDir.path}/test_vpn_bypass.txt')..writeAsStringSync('Transfer through Reverse TCP Channel');

    final rxTransport = LanTransport();
    final txTransport = LanTransport();

    final rxDevice = DeviceInfo(
      id: 'rx_phone_vpn',
      name: 'Redmi Note 9S (with VPN)',
      deviceType: DeviceType.phone,
      ipAddresses: ['127.0.0.1'],
      port: 59999, // Simulate blocked/unreachable port!
      os: 'android',
    );

    final txDevice = DeviceInfo(
      id: 'tx_pc',
      name: 'Windows PC',
      deviceType: DeviceType.desktop,
      ipAddresses: ['127.0.0.1'],
      port: 0,
      os: 'windows',
    );

    late TransferManager rxManager;
    late TransferManager txManager;

    // Stream controller to simulate discovery UDP broadcast of reverse signal
    final signalChannel = StreamController<ReverseConnectSignal>.broadcast();

    txManager = TransferManager(
      transport: txTransport,
      myDevice: txDevice,
      saveDirectory: senderDir.path,
      onSendReverseSignal: (signal, {targetIps}) async {
        // Sender emits UDP reverse signal burst to receiver
        signalChannel.add(signal);
      },
    );
    await txManager.startListening(port: 0);

    rxManager = TransferManager(
      transport: rxTransport,
      myDevice: rxDevice,
      saveDirectory: receiverDir.path,
      onApprovalRequired: (_) async => true,
    );

    // Receiver listens to reverse connect signals
    final sub = signalChannel.stream.listen((signal) {
      if (signal.targetDeviceId == rxDevice.id) {
        rxManager.handleReverseConnectSignal(signal);
      }
    });

    // Sender tries to send to rxDevice at port 59999 (which is NOT listening, simulating VPN block)
    final session = await txManager.sendFiles(
      targetDevice: rxDevice,
      files: [
        FileMetadata(
          id: 'rev_file_1',
          name: 'test_vpn_bypass.txt',
          size: await testFile.length(),
          localAbsolutePath: testFile.path,
        ),
      ],
      parallelStreams: 1,
    );

    expect(session.status, TransferStatus.completed);
    expect(session.activeEndpoint, contains('Reverse TCP Channel'));

    final receivedFile = File(p.join(receiverDir.path, 'test_vpn_bypass.txt'));
    expect(await receivedFile.exists(), isTrue);
    expect(await receivedFile.readAsString(), 'Transfer through Reverse TCP Channel');

    await sub.cancel();
    await signalChannel.close();
    await txManager.dispose();
    await rxManager.dispose();
  });
}
