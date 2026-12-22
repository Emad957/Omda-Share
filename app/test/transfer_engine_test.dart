import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/domain/models/protocol_packet.dart';
import 'package:omdashare/domain/models/transfer_session.dart';
import 'package:omdashare/engine/chunk_receiver.dart';
import 'package:omdashare/engine/chunk_streamer.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('omdashare_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ChunkStreamer & ChunkReceiver Tests', () {
    test('ChunkStreamer reads large file in 256KB chunks without whole-file buffering', () async {
      final sampleFile = File('${tempDir.path}/sample.bin');
      const totalSize = 1024 * 1024; // 1 MB
      final rawBytes = Uint8List(totalSize);
      for (int i = 0; i < totalSize; i++) {
        rawBytes[i] = i % 256;
      }
      await sampleFile.writeAsBytes(rawBytes);

      const chunkSize = 256 * 1024;
      final streamer = ChunkStreamer(
        filePath: sampleFile.path,
        chunkSize: chunkSize,
      );

      await streamer.open();
      expect(streamer.fileLength, totalSize);
      expect(streamer.currentOffset, 0);

      int chunkCount = 0;
      int bytesReadTotal = 0;

      while (!streamer.isFinished) {
        final chunk = await streamer.readNextChunk();
        if (chunk == null) break;
        chunkCount++;
        bytesReadTotal += chunk.data.length;
        expect(chunk.data.length, chunkSize);
      }

      expect(chunkCount, 4);
      expect(bytesReadTotal, totalSize);
      expect(streamer.isFinished, isTrue);

      final expectedSha = sha256.convert(rawBytes).toString();
      final actualSha = streamer.finalizeSha256();
      expect(actualSha, expectedSha);

      await streamer.close();
    });

    test('Resume logic: ChunkReceiver detects partial file and resumes from offset', () async {
      final sampleFile = File('${tempDir.path}/sample.bin');
      const totalSize = 512 * 1024; // 512 KB
      final rawBytes = Uint8List(totalSize);
      for (int i = 0; i < totalSize; i++) {
        rawBytes[i] = (i * 7) % 256;
      }
      await sampleFile.writeAsBytes(rawBytes);

      final expectedSha = sha256.convert(rawBytes).toString();

      final destFilePath = '${tempDir.path}/received.bin';
      final receiver = ChunkReceiver(
        destinationPath: destFilePath,
        expectedSize: totalSize,
        expectedSha256: expectedSha,
      );

      // Simulate partial transfer: write first 200 KB to .part
      final partFile = File('$destFilePath.part');
      await partFile.writeAsBytes(rawBytes.sublist(0, 200 * 1024));

      // Receiver checks resume offset
      final resumeOffset = await receiver.checkResumeOffset();
      expect(resumeOffset, 200 * 1024);

      // Open receiver at resume offset
      await receiver.open();

      // Stream remaining bytes from sender
      final remainingData = rawBytes.sublist(200 * 1024);
      await receiver.writeChunk(offset: 200 * 1024, data: Uint8List.fromList(remainingData));

      final success = await receiver.finalizeFile();
      expect(success, isTrue);

      // Verify final file
      final finalFile = File(destFilePath);
      expect(await finalFile.exists(), isTrue);
      expect(await finalFile.length(), totalSize);
      expect(await finalFile.readAsBytes(), rawBytes);
    });

    test('Integrity Check: detects corrupted chunks and rejects bad SHA-256', () async {
      const totalSize = 64 * 1024;
      final rawBytes = Uint8List(totalSize);
      rawBytes.fillRange(0, totalSize, 42);

      final wrongSha = 'bad0000000000000000000000000000000000000000000000000000000000000';

      final destFilePath = '${tempDir.path}/corrupt_test.bin';
      final receiver = ChunkReceiver(
        destinationPath: destFilePath,
        expectedSize: totalSize,
        expectedSha256: wrongSha,
      );

      await receiver.open();
      await receiver.writeChunk(offset: 0, data: rawBytes);
      final verified = await receiver.finalizeFile();

      expect(verified, isFalse);
      expect(await File(destFilePath).exists(), isFalse);
    });
  });

  group('Protocol Framing & Packet Decoder Tests', () {
    test('Encodes and decodes protocol packets with fragmented TCP streaming', () {
      final packet = ProtocolPacket.fromJson(PacketType.handshakeRequest, {
        'testKey': 'testValue',
        'number': 12345,
      });

      final wireBytes = packet.toBytes();

      // Split wire bytes across multiple simulated TCP chunks
      final part1 = wireBytes.sublist(0, 3);
      final part2 = wireBytes.sublist(3, 10);
      final part3 = wireBytes.sublist(10);

      final decoder = PacketStreamDecoder();
      expect(decoder.feed(part1), isEmpty);
      expect(decoder.feed(part2), isEmpty);

      final decodedList = decoder.feed(part3);
      expect(decodedList.length, 1);

      final decoded = decodedList.first;
      expect(decoded.type, PacketType.handshakeRequest);
      expect(decoded.asJson['testKey'], 'testValue');
      expect(decoded.asJson['number'], 12345);
    });

    test('Encodes and decodes CHUNK_DATA payload accurately', () {
      final chunkData = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      final packet = ProtocolPacket.createChunkPacket(
        fileId: 'file_42',
        offset: 1048576,
        chunkData: chunkData,
      );

      final decoded = ProtocolPacket.decodeChunkPayload(packet.payload);
      expect(decoded.fileId, 'file_42');
      expect(decoded.offset, 1048576);
      expect(decoded.data, chunkData);
    });
  });

  group('End-to-End TransferManager Loopback Transfer', () {
    test('Transfers file via LanTransport over TCP with parallel streams and verification', () async {
      // 1. Create a 2 MB test file
      final senderDir = Directory('${tempDir.path}/sender')..createSync();
      final receiverDir = Directory('${tempDir.path}/receiver')..createSync();

      const testFileSize = 2 * 1024 * 1024; // 2 MB
      final testBytes = Uint8List(testFileSize);
      for (int i = 0; i < testFileSize; i++) {
        testBytes[i] = (i ^ 0xAA) % 256;
      }

      final sourceFile = File('${senderDir.path}/fast_transfer.dat');
      await sourceFile.writeAsBytes(testBytes);
      final fileSha256 = sha256.convert(testBytes).toString();

      // Setup sender and receiver devices
      const testPort = 53390;
      final receiverDevice = DeviceInfo(
        id: 'rx_device_1',
        name: 'Receiver Phone',
        deviceType: DeviceType.phone,
        ipAddresses: ['127.0.0.1'],
        port: testPort,
        os: 'android',
      );

      final senderDevice = DeviceInfo(
        id: 'tx_device_1',
        name: 'Sender Phone',
        deviceType: DeviceType.phone,
        ipAddresses: ['127.0.0.1'],
        port: 53391,
        os: 'android',
      );

      // Initialize Transports and Managers
      final rxTransport = LanTransport();
      final txTransport = LanTransport();

      final rxManager = TransferManager(
        transport: rxTransport,
        myDevice: receiverDevice,
        saveDirectory: receiverDir.path,
        onApprovalRequired: (manifest) async => true, // auto approve
      );

      final txManager = TransferManager(
        transport: txTransport,
        myDevice: senderDevice,
        saveDirectory: senderDir.path,
      );

      await rxManager.startListening(port: testPort);

      final filesToSend = [
        FileMetadata(
          id: 'file_001',
          name: 'fast_transfer.dat',
          size: testFileSize,
          sha256: fileSha256,
          localAbsolutePath: sourceFile.path,
        ),
      ];

      // Execute transfer
      final session = await txManager.sendFiles(
        targetDevice: receiverDevice,
        files: filesToSend,
        parallelStreams: 2,
      );

      expect(session.status, TransferStatus.completed);
      expect(session.transferredBytes, testFileSize);

      // Verify received file on disk
      final receivedFile = File('${receiverDir.path}/fast_transfer.dat');
      expect(await receivedFile.exists(), isTrue);
      expect(await receivedFile.length(), testFileSize);

      final receivedBytes = await receivedFile.readAsBytes();
      final receivedSha = sha256.convert(receivedBytes).toString();
      expect(receivedSha, fileSha256);

      // Cleanup
      await txManager.dispose();
      await rxManager.dispose();
    });
  });
}
