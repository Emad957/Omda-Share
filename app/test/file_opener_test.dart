import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_manifest.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/services/file_opener_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileOpenerService & File Actions Tests', () {
    test('Non-existent file returns FileOpenStatus.fileNotFound safely', () async {
      const nonExistentPath = 'C:/non_existent_folder_xyz/app_file.apk';
      final status = await FileOpenerService.openFile(nonExistentPath);
      expect(status, equals(FileOpenStatus.fileNotFound));
    });

    test('TransferSession stores and resolves local absolute paths for files', () {
      final senderDevice = DeviceInfo(
        id: 'dev_pc',
        name: 'Windows PC',
        deviceType: DeviceType.desktop,
        ipAddresses: ['192.168.1.2'],
        port: 53318,
        os: 'windows',
      );

      final f1 = FileMetadata(
        id: 'f_apk',
        name: 'telegram.apk',
        size: 50 * 1024 * 1024,
        localAbsolutePath: 'C:/Users/User/Downloads/telegram.apk',
      );

      final f2 = FileMetadata(
        id: 'f_video',
        name: 'vacation.mp4',
        size: 150 * 1024 * 1024,
      );

      final manifest = FileManifest(
        sessionId: 'sess_open_test',
        senderDevice: senderDevice,
        files: [f1, f2],
        pairingCode: '123456',
      );

      final session = TransferSession(
        sessionId: 'sess_open_test',
        peerDevice: senderDevice,
        isSender: false,
        manifest: manifest,
      );

      // f1 has localAbsolutePath from constructor
      expect(session.getResolvedPath('f_apk'), equals('C:/Users/User/Downloads/telegram.apk'));

      // f2 is received without initial localAbsolutePath; receiver assigns it on disk
      session.fileLocalPaths['f_video'] = '/storage/emulated/0/Download/OmdaShare/vacation.mp4';
      expect(session.getResolvedPath('f_video'), equals('/storage/emulated/0/Download/OmdaShare/vacation.mp4'));
    });

    test('Temporary real file can be checked by FileOpenerService', () async {
      final tempDir = await Directory.systemTemp.createTemp('omda_open_test_');
      final tempFile = File('${tempDir.path}/sample.txt');
      await tempFile.writeAsString('Hello OmdaShare');

      try {
        expect(await tempFile.exists(), isTrue);
        // On desktop headless test environment, openFile might invoke Process.run or OpenFilex
        final status = await FileOpenerService.openFile(tempFile.path);
        expect(status, isIn([FileOpenStatus.opened, FileOpenStatus.error]));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
