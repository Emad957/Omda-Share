import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/core/encryption_service.dart';

void main() {
  group('EncryptionService Tests (X25519 & ChaCha20-Poly1305)', () {
    test('Diffie-Hellman key exchange derives matching session keys and matching PINs', () async {
      // Alice (Sender)
      final aliceKeyPair = await EncryptionService.generateKeyPair();
      final alicePublicKey = await EncryptionService.getPublicKeyBytes(aliceKeyPair);

      // Bob (Receiver)
      final bobKeyPair = await EncryptionService.generateKeyPair();
      final bobPublicKey = await EncryptionService.getPublicKeyBytes(bobKeyPair);

      const sessionId = 'session_test_xyz_123';

      // Both derive shared key independently
      final aliceDerivedKey = await EncryptionService.deriveSessionKey(
        myKeyPair: aliceKeyPair,
        peerPublicKeyBytes: bobPublicKey,
        sessionId: sessionId,
      );

      final bobDerivedKey = await EncryptionService.deriveSessionKey(
        myKeyPair: bobKeyPair,
        peerPublicKeyBytes: alicePublicKey,
        sessionId: sessionId,
      );

      final aliceKeyBytes = await aliceDerivedKey.extractBytes();
      final bobKeyBytes = await bobDerivedKey.extractBytes();

      expect(aliceKeyBytes, equals(bobKeyBytes));

      // Derive human-verifiable 6-digit PIN
      final alicePin = await EncryptionService.deriveVerificationPin(
        sessionKey: aliceDerivedKey,
        sessionId: sessionId,
      );

      final bobPin = await EncryptionService.deriveVerificationPin(
        sessionKey: bobDerivedKey,
        sessionId: sessionId,
      );

      expect(alicePin, equals(bobPin));
      expect(alicePin.length, equals(6));
      expect(int.tryParse(alicePin), isNotNull);
    });

    test('ChaCha20-Poly1305 encrypts and decrypts binary payloads cleanly', () async {
      final keyPairA = await EncryptionService.generateKeyPair();
      final keyPairB = await EncryptionService.generateKeyPair();
      final pkB = await EncryptionService.getPublicKeyBytes(keyPairB);

      final sessionKey = await EncryptionService.deriveSessionKey(
        myKeyPair: keyPairA,
        peerPublicKeyBytes: pkB,
        sessionId: 'session_test_enc',
      );

      final originalData = utf8.encode('Top Secret Chunk Payload with sensitive data 12345');
      final encrypted = await EncryptionService.encryptPayload(
        plaintext: Uint8List.fromList(originalData),
        secretKey: sessionKey,
        sequenceNumber: 1,
        isSender: true,
      );

      expect(encrypted, isNot(equals(originalData)));
      expect(encrypted.length, equals(originalData.length + 28)); // 12 nonce + 16 mac

      final decrypted = await EncryptionService.decryptPayload(
        encryptedData: encrypted,
        secretKey: sessionKey,
      );

      expect(utf8.decode(decrypted), equals('Top Secret Chunk Payload with sensitive data 12345'));
    });

    test('Tampering with ciphertext causes Poly1305 authentication failure', () async {
      final keyPairA = await EncryptionService.generateKeyPair();
      final keyPairB = await EncryptionService.generateKeyPair();
      final pkB = await EncryptionService.getPublicKeyBytes(keyPairB);

      final sessionKey = await EncryptionService.deriveSessionKey(
        myKeyPair: keyPairA,
        peerPublicKeyBytes: pkB,
        sessionId: 'session_test_tamper',
      );

      final encrypted = await EncryptionService.encryptPayload(
        plaintext: Uint8List.fromList([1, 2, 3, 4, 5]),
        secretKey: sessionKey,
        sequenceNumber: 42,
        isSender: true,
      );

      // Flip a bit in the ciphertext
      final tampered = Uint8List.fromList(encrypted);
      tampered[15] ^= 0xFF;

      expect(
        () async => await EncryptionService.decryptPayload(
          encryptedData: tampered,
          secretKey: sessionKey,
        ),
        throwsA(anything),
      );
    });
  });
}
