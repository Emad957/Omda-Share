import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

void main() async {
  print('=== OmdaShare Micro-Benchmark & Profiler ===');
  const sizeMb = 50;
  final totalBytes = sizeMb * 1024 * 1024;
  final tempFile = File('${Directory.systemTemp.path}/profile_test_${sizeMb}mb.dat');
  
  // 1. Prepare test file
  final randomData = Uint8List(1024 * 1024);
  for (int i = 0; i < randomData.length; i++) {
    randomData[i] = (i & 0xFF);
  }
  final sink = tempFile.openWrite();
  for (int i = 0; i < sizeMb; i++) {
    sink.add(randomData);
  }
  await sink.close();

  try {
    // Stage 1: Disk Read
    final swDisk = Stopwatch()..start();
    final raf = await tempFile.open(mode: FileMode.read);
    final buffer = Uint8List(1024 * 1024);
    int readBytes = 0;
    while (readBytes < totalBytes) {
      final n = await raf.readInto(buffer);
      if (n == 0) break;
      readBytes += n;
    }
    await raf.close();
    swDisk.stop();
    final diskMbSec = (totalBytes / (1024 * 1024)) / (swDisk.elapsedMilliseconds / 1000.0);
    print('1. Disk Read (1MB buffer, readInto): ${swDisk.elapsedMilliseconds}ms -> ${diskMbSec.toStringAsFixed(1)} MB/s');

    // Stage 2: Incremental SHA-256
    final swHash = Stopwatch()..start();
    final hashDigest = await tempFile.openRead().transform(sha256).single;
    swHash.stop();
    final hashMbSec = (totalBytes / (1024 * 1024)) / (swHash.elapsedMilliseconds / 1000.0);
    print('2. SHA-256 Hash Stream: ${swHash.elapsedMilliseconds}ms (${hashDigest.toString().substring(0, 8)}...) -> ${hashMbSec.toStringAsFixed(1)} MB/s');

    // Stage 3: Pure-Dart ChaCha20-Poly1305 (256KB chunk)
    final algorithm = Chacha20.poly1305Aead();
    final secretKey = await algorithm.newSecretKey();
    final chunk256 = Uint8List(256 * 1024);
    final swCrypto256 = Stopwatch()..start();
    final count256 = totalBytes ~/ (256 * 1024);
    for (int i = 0; i < count256; i++) {
      final nonce = algorithm.newNonce();
      await algorithm.encrypt(chunk256, secretKey: secretKey, nonce: nonce);
    }
    swCrypto256.stop();
    final crypto256MbSec = (totalBytes / (1024 * 1024)) / (swCrypto256.elapsedMilliseconds / 1000.0);
    print('3. ChaCha20-Poly1305 (256KB chunks, pure-Dart): ${swCrypto256.elapsedMilliseconds}ms -> ${crypto256MbSec.toStringAsFixed(1)} MB/s');

    // Stage 4: Pure-Dart ChaCha20-Poly1305 (1MB chunk)
    final chunk1024 = Uint8List(1024 * 1024);
    final swCrypto1024 = Stopwatch()..start();
    final count1024 = sizeMb;
    for (int i = 0; i < count1024; i++) {
      final nonce = algorithm.newNonce();
      await algorithm.encrypt(chunk1024, secretKey: secretKey, nonce: nonce);
    }
    swCrypto1024.stop();
    final crypto1024MbSec = (totalBytes / (1024 * 1024)) / (swCrypto1024.elapsedMilliseconds / 1000.0);
    print('4. ChaCha20-Poly1305 (1MB chunks, pure-Dart): ${swCrypto1024.elapsedMilliseconds}ms -> ${crypto1024MbSec.toStringAsFixed(1)} MB/s');

    // Stage 5: Raw Loopback TCP Socket (1MB buffer, TCP_NODELAY)
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    int receivedTotal = 0;
    final rxCompleter = Completer<void>();
    server.listen((client) {
      client.listen((data) {
        receivedTotal += data.length;
        if (receivedTotal >= totalBytes) {
          rxCompleter.complete();
        }
      });
    });

    final senderSocket = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    senderSocket.setOption(SocketOption.tcpNoDelay, true);

    final swSocket = Stopwatch()..start();
    for (int i = 0; i < sizeMb; i++) {
      senderSocket.add(chunk1024);
      await senderSocket.flush();
    }
    await rxCompleter.future;
    swSocket.stop();
    await senderSocket.close();
    await server.close();
    final socketMbSec = (totalBytes / (1024 * 1024)) / (swSocket.elapsedMilliseconds / 1000.0);
    print('5. Raw TCP Loopback (1MB chunks, TCP_NODELAY): ${swSocket.elapsedMilliseconds}ms -> ${socketMbSec.toStringAsFixed(1)} MB/s');

  } finally {
    if (tempFile.existsSync()) tempFile.deleteSync();
  }
}
