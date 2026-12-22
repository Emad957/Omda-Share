import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/services/system_share_service.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omda_launch_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Encrypted clipboard beam delivers UTF-8 text end-to-end', () async {
    final senderTransport = LanTransport();
    final receiverTransport = LanTransport();

    final senderDevice = DeviceInfo(
      id: 'clip_sender',
      name: 'Sender PC',
      deviceType: DeviceType.desktop,
      os: 'windows',
      ipAddresses: ['127.0.0.1'],
      port: 0,
    );
    final receiverDevice = DeviceInfo(
      id: 'clip_receiver',
      name: 'Receiver Phone',
      deviceType: DeviceType.phone,
      os: 'android',
      ipAddresses: ['127.0.0.1'],
      port: 0,
    );

    final receivedCompleter = Completer<(DeviceInfo, String)>();

    final rxManager = TransferManager(
      transport: receiverTransport,
      myDevice: receiverDevice,
      saveDirectory: tempDir.path,
      onClipboardTextReceived: (sender, text) {
        if (!receivedCompleter.isCompleted) {
          receivedCompleter.complete((sender, text));
        }
      },
    );
    final txManager = TransferManager(
      transport: senderTransport,
      myDevice: senderDevice,
      saveDirectory: tempDir.path,
    );

    try {
      await rxManager.startListening(port: 0);
      final target = receiverDevice.copyWith(port: rxManager.boundPort!);

      const secretMessage = 'أهلاً OmdaShare! https://example.com/test?id=42';
      final ok = await txManager.sendClipboardText(
        targetDevice: target,
        text: secretMessage,
      );
      expect(ok, isTrue);

      final (from, text) = await receivedCompleter.future.timeout(
        const Duration(seconds: 5),
      );
      expect(from.id, senderDevice.id);
      expect(text, secretMessage);
    } finally {
      await txManager.dispose();
      await rxManager.dispose();
    }
  });

  test('Updating TransferManager.saveDirectory routes subsequent files to new folder', () async {
    final dirA = Directory('${tempDir.path}/dir_a')..createSync();
    final dirB = Directory('${tempDir.path}/dir_b')..createSync();
    final srcFile = File('${tempDir.path}/hello.txt')..writeAsStringSync('Moved save dir!');

    final txTransport = LanTransport();
    final rxTransport = LanTransport();

    final sender = DeviceInfo(
      id: 'tx_save',
      name: 'Tx',
      deviceType: DeviceType.desktop,
      os: 'windows',
      ipAddresses: ['127.0.0.1'],
      port: 0,
    );
    final receiver = DeviceInfo(
      id: 'rx_save',
      name: 'Rx',
      deviceType: DeviceType.phone,
      os: 'android',
      ipAddresses: ['127.0.0.1'],
      port: 0,
    );

    final rxManager = TransferManager(
      transport: rxTransport,
      myDevice: receiver,
      saveDirectory: dirA.path,
      onApprovalRequired: (_) async => true,
    );
    final txManager = TransferManager(
      transport: txTransport,
      myDevice: sender,
      saveDirectory: tempDir.path,
    );

    try {
      await rxManager.startListening(port: 0);
      rxManager.saveDirectory = dirB.path;

      final target = receiver.copyWith(port: rxManager.boundPort!);
      final session = await txManager.sendFiles(
        targetDevice: target,
        files: [
          FileMetadata(
            id: 'f_save_1',
            name: 'hello.txt',
            size: await srcFile.length(),
            localAbsolutePath: srcFile.path,
          ),
        ],
        parallelStreams: 1,
      );
      expect(session.status, TransferStatus.completed);
      expect(await File('${dirB.path}/hello.txt').exists(), isTrue);
      expect(await File('${dirA.path}/hello.txt').exists(), isFalse);
    } finally {
      await txManager.dispose();
      await rxManager.dispose();
    }
  });

  test('SystemShareService parses CLI arguments and queries free disk space', () async {
    final sampleFile = File('${tempDir.path}/shared.txt')..writeAsStringSync('hi');
    final sampleDir = Directory('${tempDir.path}/shared_folder')..createSync();

    final payload = await SystemShareService.consumeInitialPayload([
      '--ignored-flag',
      '${tempDir.path}/does_not_exist.txt',
      sampleFile.path,
      sampleDir.path,
    ]);

    expect(payload, isNotNull);
    expect(payload!.rawPaths, containsAll([sampleFile.path, sampleDir.path]));
    expect(payload.rawPaths.length, 2);

    final freeBytes = await SystemShareService.getAvailableStorageBytes(tempDir.path);
    if (Platform.isWindows) {
      expect(freeBytes, isNotNull);
      expect(freeBytes!, greaterThan(0));
    }
  });
}
