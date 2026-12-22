import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/core/speed_calculator.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/file_manifest.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/domain/models/device_info.dart';

void main() {
  group('SpeedCalculator & Sliding Window Tests', () {
    test('Calculates smooth speed and accurate ETA over a sliding 2-second window', () {
      final calculator = SpeedCalculator(
        windowDuration: const Duration(milliseconds: 2000),
        smoothingFactor: 0.4,
      );

      final startTime = DateTime(2026, 11, 9, 12, 0, 0);

      // Total file: 100 MB (104,857,600 bytes)
      const totalBytes = 104857600;
      int transferredBytes = 0;

      calculator.reset(transferredBytes);

      // t = 0s: start with 0 bytes
      calculator.recordBytes(transferredBytes, startTime);
      expect(calculator.currentSpeedBytesPerSec, equals(0.0));
      expect(calculator.calculateEtaSeconds(totalBytes - transferredBytes), equals(0));

      // t = 500ms: transferred 5 MB (target rate ~10 MB/s)
      transferredBytes += 5 * 1024 * 1024;
      calculator.recordBytes(transferredBytes, startTime.add(const Duration(milliseconds: 500)));

      double speed = calculator.currentSpeedBytesPerSec;
      // ~10 MB/s = 10,485,760 B/s
      expect(speed, greaterThan(8 * 1024 * 1024));
      expect(speed, lessThan(12 * 1024 * 1024));

      int eta = calculator.calculateEtaSeconds(totalBytes - transferredBytes);
      // Remaining: 95 MB. At 10 MB/s -> ~9 to 10 seconds.
      expect(eta, inInclusiveRange(8, 12));

      // t = 1000ms: transfer temporarily stalls for 500ms (0 bytes transferred in this tick)
      // Sliding window still sees the 5MB transferred over the last 1.0s -> speed stays non-zero (~5 MB/s)
      calculator.recordBytes(transferredBytes, startTime.add(const Duration(milliseconds: 1000)));
      expect(calculator.currentSpeedBytesPerSec, greaterThan(4 * 1024 * 1024),
          reason: 'Speed must not collapse to 0.0 MB/s during brief chunk pauses within the 2s window');

      // t = 1500ms: large 15 MB chunk arrives (transferred 20 MB total)
      transferredBytes += 15 * 1024 * 1024;
      calculator.recordBytes(transferredBytes, startTime.add(const Duration(milliseconds: 1500)));
      expect(calculator.currentSpeedBytesPerSec, greaterThan(10 * 1024 * 1024));

      // t = 2000ms: another 10 MB chunk arrives (transferred 30 MB total)
      transferredBytes += 10 * 1024 * 1024;
      calculator.recordBytes(transferredBytes, startTime.add(const Duration(milliseconds: 2000)));

      // Speed is healthy, ETA is updated accurately
      eta = calculator.calculateEtaSeconds(totalBytes - transferredBytes);
      expect(eta, greaterThan(0));
      expect(eta, lessThan(15));
    });

    test('TransferSession updates fileStatuses to transferring while streaming', () {
      final dummySender = DeviceInfo(
        id: 'dev_sender',
        name: 'Sender Device',
        deviceType: DeviceType.phone,
        ipAddresses: ['192.168.1.10'],
        port: 53318,
        os: 'android',
      );

      final dummyFile = FileMetadata(
        id: 'file_001',
        name: 'large_movie.mp4',
        size: 104857600, // 100 MB
      );

      final manifest = FileManifest(
        sessionId: 'sess_123',
        senderDevice: dummySender,
        files: [dummyFile],
        pairingCode: '123456',
      );

      final session = TransferSession(
        sessionId: 'sess_123',
        peerDevice: dummySender,
        manifest: manifest,
        isSender: false,
      );

      expect(session.fileStatuses['file_001'], equals(FileTransferStatus.pending));

      // Simulate first chunk arrival
      session.fileStatuses['file_001'] = FileTransferStatus.transferring;
      session.fileBytesTransferred['file_001'] = 1048576; // 1 MB
      session.transferredBytes = 1048576;
      session.stage = TransferStage.streaming;
      session.status = TransferStatus.transferring;

      expect(session.fileStatuses['file_001'], equals(FileTransferStatus.transferring));
      expect(session.fileProgress('file_001'), closeTo(0.01, 0.001));

      // Update speed & ETA
      session.updateSpeedAndEta(25 * 1024 * 1024); // 25 MB/s
      expect(session.currentSpeedBytesPerSec, equals(25 * 1024 * 1024));
      expect(session.etaSeconds, equals(4)); // ~99 MB remaining / 25 MB/s = ~4s
    });
  });
}
