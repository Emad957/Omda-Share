import 'dart:io';
import 'dart:math';
import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';

class CryptoUtils {
  static final _random = Random.secure();

  /// Generates a random alphanumeric session token
  static String generateSessionToken([int length = 24]) {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(length, (_) => chars[_random.nextInt(chars.length)]).join();
  }

  /// Generates a short 6-digit verification / pairing code for human verification
  static String generatePairingCode() {
    final code = _random.nextInt(900000) + 100000;
    return code.toString();
  }

  /// Calculates SHA-256 checksum of a file efficiently by streaming chunks
  static Future<String> calculateFileSha256(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return '';

    final output = AccumulatorSink<Digest>();
    final input = sha256.startChunkedConversion(output);

    final stream = file.openRead();
    await for (final chunk in stream) {
      input.add(chunk);
    }
    input.close();

    return output.events.single.toString();
  }

  /// Computes SHA-256 of byte array
  static String computeSha256Bytes(List<int> bytes) {
    return sha256.convert(bytes).toString();
  }
}
