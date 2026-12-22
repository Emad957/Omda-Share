import 'dart:io';

import 'package:flutter/services.dart';

import 'logger.dart';

/// ChaCha20-Poly1305 through the Android platform provider.
///
/// The pure-Dart implementation in `package:cryptography` tops out near
/// 20 MB/s per stream, which caps a whole transfer. Android has had the cipher
/// in the JCE since API 28 (BoringSSL underneath), so on those devices we use
/// it and fall back to Dart everywhere else.
class NativeCrypto {
  static const MethodChannel _channel = MethodChannel('com.omdashare.app/p2p');

  static bool? _available;

  /// Cached capability check, so this costs one channel round trip per app run.
  static Future<bool> isAvailable() async {
    if (!Platform.isAndroid) return false;
    if (_available != null) return _available!;
    try {
      _available = await _channel.invokeMethod<bool>('chacha20Available') ?? false;
    } catch (e) {
      AppLogger.warning('Native ChaCha20 probe failed: $e');
      _available = false;
    }
    // Visible in Settings → السجلات, so the crypto path in use is verifiable.
    AppLogger.info('Native ChaCha20 available: $_available');
    return _available!;
  }

  /// Returns `ciphertext || tag`, or null when the platform call failed.
  static Future<Uint8List?> encrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List plaintext,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('chacha20Encrypt', {
        'key': key,
        'nonce': nonce,
        'data': plaintext,
      });
    } catch (_) {
      return null;
    }
  }

  /// Takes `ciphertext || tag`, returns the plaintext, or null on failure.
  static Future<Uint8List?> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List ciphertextAndTag,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('chacha20Decrypt', {
        'key': key,
        'nonce': nonce,
        'data': ciphertextAndTag,
      });
    } catch (_) {
      return null;
    }
  }
}
