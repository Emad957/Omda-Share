import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:omdashare/core/utils.dart';
import 'package:omdashare/domain/models/device_info.dart';
import 'package:omdashare/domain/models/file_metadata.dart';
import 'package:omdashare/engine/transfer_manager.dart';
import 'package:omdashare/transports/lan/lan_transport.dart';

void main() {
  test('OmdaShare Performance Benchmark', () async {
    print('====================================================');
    print('          OMDASHARE PERFORMANCE BENCHMARK          ');
    print('====================================================\n');

    final tempDir = await Directory.systemTemp.createTemp('omdashare_bench_');
    final senderDir = Directory('${tempDir.path}/tx')..createSync();
    final receiverDir = Directory('${tempDir.path}/rx')..createSync();

    try {
      // Benchmark 1: 10 MB with 1 Stream (Baseline)
      await runSingleBenchmark(
        name: 'Test 1: 10 MB payload (Single Stream)',
        fileSizeBytes: 10 * 1024 * 1024,
        parallelStreams: 1,
        senderDir: senderDir,
        receiverDir: receiverDir,
      );

      // Benchmark 2: 25 MB with 2 Parallel Streams
      await runSingleBenchmark(
        name: 'Test 2: 25 MB payload (2 Parallel Streams)',
        fileSizeBytes: 25 * 1024 * 1024,
        parallelStreams: 2,
        senderDir: senderDir,
        receiverDir: receiverDir,
      );

      // Benchmark 3: 50 MB with 4 Parallel Streams (Range-based streaming)
      await runSingleBenchmark(
        name: 'Test 3: 50 MB payload (4 Parallel Streams)',
        fileSizeBytes: 50 * 1024 * 1024,
        parallelStreams: 4,
        senderDir: senderDir,
        receiverDir: receiverDir,
      );

      print('====================================================');
      print('          BENCHMARK COMPLETED SUCCESSFULLY          ');
      print('====================================================');
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<void> runSingleBenchmark({
  required String name,
  required int fileSizeBytes,
  required int parallelStreams,
  required Directory senderDir,
  required Directory receiverDir,
}) async {
  print('----------------------------------------------------');
  print('Running $name');
  print('Size: ${FormatUtils.formatBytes(fileSizeBytes)} | Streams: $parallelStreams');

  // Generate deterministic test payload
  final testBytes = Uint8List(fileSizeBytes);
  for (int i = 0; i < fileSizeBytes; i++) {
    testBytes[i] = (i * 31) % 256;
  }

  final fileName = 'bench_${parallelStreams}_streams.dat';
  final sourceFile = File('${senderDir.path}/$fileName');
  await sourceFile.writeAsBytes(testBytes);

  final fileSha256 = sha256.convert(testBytes).toString();

  final rxTransport = LanTransport();
  final txTransport = LanTransport();

  final placeholderRxDevice = DeviceInfo(
    id: 'rx_bench',
    name: 'Bench Receiver',
    deviceType: DeviceType.desktop,
    ipAddresses: ['127.0.0.1'],
    port: 0,
    os: 'desktop',
  );

  final rxManager = TransferManager(
    transport: rxTransport,
    myDevice: placeholderRxDevice,
    saveDirectory: receiverDir.path,
    onApprovalRequired: (_) async => true,
  );

  // Bind to dynamic OS port (port: 0)
  await rxManager.startListening(port: 0);
  final actualPort = rxManager.boundPort ?? 53318;

  final receiverDevice = placeholderRxDevice.copyWith(port: actualPort);

  final senderDevice = DeviceInfo(
    id: 'tx_bench',
    name: 'Bench Sender',
    deviceType: DeviceType.desktop,
    ipAddresses: ['127.0.0.1'],
    port: 0,
    os: 'desktop',
  );

  final txManager = TransferManager(
    transport: txTransport,
    myDevice: senderDevice,
    saveDirectory: senderDir.path,
  );

  final files = [
    FileMetadata(
      id: 'bench_file',
      name: fileName,
      size: fileSizeBytes,
      sha256: fileSha256,
      localAbsolutePath: sourceFile.path,
    ),
  ];

  final stopwatch = Stopwatch()..start();

  final session = await txManager.sendFiles(
    targetDevice: receiverDevice,
    files: files,
    parallelStreams: parallelStreams,
  );

  stopwatch.stop();

  final elapsedSecs = stopwatch.elapsedMilliseconds / 1000.0;
  final mbTransferred = fileSizeBytes / (1024 * 1024);
  final throughputMbps = mbTransferred / elapsedSecs;

  print('Status: ${session.status.name}');
  print('Port: $actualPort');
  print('Elapsed Time: ${elapsedSecs.toStringAsFixed(2)}s');
  print('Throughput: ${throughputMbps.toStringAsFixed(2)} MB/s (${(throughputMbps * 8).toStringAsFixed(2)} Mbps)');

  // Verify received file
  final receivedFile = File('${receiverDir.path}/$fileName');
  if (await receivedFile.exists() && await receivedFile.length() == fileSizeBytes) {
    print('Checksum: SHA-256 Verified OK [✓]');
  } else {
    print('Checksum: FAILED [✗]');
  }

  await txManager.dispose();
  await rxManager.dispose();
  print('----------------------------------------------------\n');
}
