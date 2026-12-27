import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as std_crypto;
import 'package:cryptography/cryptography.dart';
import '../../domain/models/protocol_packet.dart';
import 'crypto_pool.dart';
import 'native_crypto.dart';

export 'crypto_pool.dart';

/// Session setup (X25519 + HKDF + PIN) and chunk encryption entry points.
///
/// Small control packets are encrypted inline; large data chunks are offloaded
/// to a worker isolate so the UI isolate keeps servicing the sockets.
class EncryptionService {
  static final X25519 _x25519 = X25519();

  /// Long-lived worker isolate pool with TransferableTypedData for fast
  /// multi-core ChaCha20-Poly1305 on platforms without native JNI crypto (e.g. Windows).
  static bool useWorkerPool = true;

  /// `SecretKey.extractBytes()` is async and allocates; chunks all share the
  /// same key, so remember the last one.
  static SecretKey? _cachedKey;
  static List<int>? _cachedKeyBytes;

  static Future<List<int>> _bytesOf(SecretKey key) async {
    if (identical(key, _cachedKey) && _cachedKeyBytes != null) {
      return _cachedKeyBytes!;
    }
    final bytes = await key.extractBytes();
    _cachedKey = key;
    _cachedKeyBytes = bytes;
    return bytes;
  }

  /// Generates a fresh ephemeral X25519 key pair for the transfer session
  static Future<SimpleKeyPair> generateKeyPair() async {
    return await _x25519.newKeyPair();
  }

  /// Extracts the 32-byte raw public key
  static Future<Uint8List> getPublicKeyBytes(SimpleKeyPair keyPair) async {
    final pk = await keyPair.extractPublicKey();
    return Uint8List.fromList(pk.bytes);
  }

  /// Derives the symmetric 256-bit session key using X25519 Diffie-Hellman + HKDF
  static Future<SecretKey> deriveSessionKey({
    required SimpleKeyPair myKeyPair,
    required List<int> peerPublicKeyBytes,
    required String sessionId,
  }) async {
    final remotePublicKey = SimplePublicKey(
      peerPublicKeyBytes,
      type: KeyPairType.x25519,
    );

    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myKeyPair,
      remotePublicKey: remotePublicKey,
    );

    final sharedSecretBytes = await sharedSecret.extractBytes();

    final hkdf = Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    );

    final sessionKey = await hkdf.deriveKey(
      secretKey: SecretKey(sharedSecretBytes),
      info: utf8.encode('OmdaShare_SessionKey_$sessionId'),
      nonce: utf8.encode(sessionId),
    );

    if (useWorkerPool && !await NativeCrypto.isAvailable()) {
      // Start the workers now so the first chunk does not wait for start-up.
      CryptoPool.instance.warmUp();
    }

    return sessionKey;
  }

  /// Computes a deterministic 6-digit verification PIN from the shared secret.
  /// Both devices compute this independently; if they match, no MITM is present.
  static Future<String> deriveVerificationPin({
    required SecretKey sessionKey,
    required String sessionId,
  }) async {
    final keyBytes = await sessionKey.extractBytes();
    final combined = <int>[...keyBytes, ...utf8.encode(sessionId)];
    final hash = std_crypto.sha256.convert(combined).bytes;

    final bd = ByteData.sublistView(Uint8List.fromList(hash));
    final pinNumber = bd.getUint32(0, Endian.big);
    final pin = (pinNumber % 900000) + 100000;
    return pin.toString();
  }

  /// Encrypts a binary payload (chunk or control packet) with ChaCha20-Poly1305.
  static Future<Uint8List> encryptPayload({
    required Uint8List plaintext,
    required SecretKey secretKey,
    required int sequenceNumber,
    required bool isSender,
  }) async {
    final keyBytes = await _bytesOf(secretKey);

    if (plaintext.length < 64 * 1024) {
      return encryptChunkBytes(plaintext, keyBytes, sequenceNumber, isSender);
    }

    // Native first on Android: it is the only way past the pure-Dart ceiling.
    if (await NativeCrypto.isAvailable()) {
      final nonce = Uint8List(12);
      final bd = ByteData.sublistView(nonce);
      bd.setUint64(0, sequenceNumber, Endian.big);
      bd.setUint32(8, isSender ? 0x01 : 0x02, Endian.big);

      final keyTyped = keyBytes is Uint8List ? keyBytes : Uint8List.fromList(keyBytes);
      final body = await NativeCrypto.encrypt(
        key: keyTyped,
        nonce: nonce,
        plaintext: plaintext,
      );
      if (body != null) {
        final out = Uint8List(12 + body.length);
        out.setRange(0, 12, nonce);
        out.setRange(12, out.length, body);
        return out;
      }
    }

    if (useWorkerPool) {
      return CryptoPool.instance.submit(
        encrypt: true,
        data: plaintext,
        keyBytes: keyBytes,
        sequenceNumber: sequenceNumber,
        isSender: isSender,
      );
    }
    return await Isolate.run(
      () => encryptWorkerTopLevel([plaintext, keyBytes, sequenceNumber, isSender]),
    );
  }

  /// Encrypts a chunk and returns the finished wire frame directly.
  /// On Android with native ChaCha20, writes `[nonce][ciphertext+tag]` straight
  /// into the frame buffer to eliminate an intermediate 1 MB copy per chunk.
  static Future<Uint8List> encryptChunkFrame({
    required String fileId,
    required int offset,
    required Uint8List plaintext,
    required SecretKey secretKey,
    required int sequenceNumber,
    required bool isSender,
  }) async {
    if (plaintext.length >= 64 * 1024 && await NativeCrypto.isAvailable()) {
      final keyBytes = await _bytesOf(secretKey);
      final nonce = Uint8List(12);
      final bd = ByteData.sublistView(nonce);
      bd.setUint64(0, sequenceNumber, Endian.big);
      bd.setUint32(8, isSender ? 0x01 : 0x02, Endian.big);
      final keyTyped =
          keyBytes is Uint8List ? keyBytes : Uint8List.fromList(keyBytes);
      final body = await NativeCrypto.encrypt(
        key: keyTyped,
        nonce: nonce,
        plaintext: plaintext,
      );
      if (body != null) {
        return ProtocolPacket.encodeEncryptedChunkFrameParts(
          fileId: fileId,
          offset: offset,
          nonce: nonce,
          ciphertextAndTag: body,
        );
      }
    }
    final encryptedBytes = await encryptPayload(
      plaintext: plaintext,
      secretKey: secretKey,
      sequenceNumber: sequenceNumber,
      isSender: isSender,
    );
    return ProtocolPacket.encodeEncryptedChunkFrame(
      fileId: fileId,
      offset: offset,
      encryptedData: encryptedBytes,
    );
  }

  /// Decrypts and authenticates payload with ChaCha20-Poly1305.
  static Future<Uint8List> decryptPayload({
    required Uint8List encryptedData,
    required SecretKey secretKey,
  }) async {
    if (encryptedData.length < 28) {
      throw const FormatException(
        'Encrypted payload too short (must be >= 28 bytes)',
      );
    }

    final keyBytes = await _bytesOf(secretKey);

    if (encryptedData.length < 64 * 1024) {
      return decryptChunkBytes(encryptedData, keyBytes);
    }

    if (await NativeCrypto.isAvailable()) {
      final nonce = Uint8List.sublistView(encryptedData, 0, 12);
      final body = Uint8List.sublistView(encryptedData, 12);
      final keyTyped = keyBytes is Uint8List ? keyBytes : Uint8List.fromList(keyBytes);
      final out = await NativeCrypto.decrypt(
        key: keyTyped,
        nonce: nonce,
        ciphertextAndTag: body,
      );
      if (out != null) return out;
    }

    if (useWorkerPool) {
      return CryptoPool.instance.submit(
        encrypt: false,
        data: encryptedData,
        keyBytes: keyBytes,
      );
    }
    return await Isolate.run(
      () => decryptWorkerTopLevel([encryptedData, keyBytes]),
    );
  }
}
