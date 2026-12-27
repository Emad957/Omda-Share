import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// ChaCha20-Poly1305 chunk crypto plus a pool of long-lived worker isolates.
///
/// Wire format: [nonce: 12B][ciphertext: N bytes][mac: 16B]

final Chacha20 _aead = Chacha20.poly1305Aead();

Uint8List _nonceFor(int sequenceNumber, bool isSender) {
  final nonce = Uint8List(12);
  final bd = ByteData.sublistView(nonce);
  bd.setUint64(0, sequenceNumber, Endian.big);
  bd.setUint32(8, isSender ? 0x01 : 0x02, Endian.big);
  return nonce;
}

Future<Uint8List> encryptChunkBytes(
  Uint8List plaintext,
  List<int> keyBytes,
  int sequenceNumber,
  bool isSender,
) async {
  final nonce = _nonceFor(sequenceNumber, isSender);
  final secretBox = await _aead.encrypt(
    plaintext,
    secretKey: SecretKey(keyBytes),
    nonce: nonce,
  );
  final cipherLen = secretBox.cipherText.length;
  final totalLen = 12 + cipherLen + 16;
  final result = Uint8List(totalLen);
  result.setRange(0, 12, nonce);
  result.setRange(12, 12 + cipherLen, secretBox.cipherText);
  result.setRange(12 + cipherLen, totalLen, secretBox.mac.bytes);
  return result;
}

Future<Uint8List> decryptChunkBytes(
  Uint8List encryptedData,
  List<int> keyBytes,
) async {
  final nonce = Uint8List.sublistView(encryptedData, 0, 12);
  final macStart = encryptedData.length - 16;
  final cipherText = Uint8List.sublistView(encryptedData, 12, macStart);
  final macBytes = Uint8List.sublistView(encryptedData, macStart);

  final decrypted = await _aead.decrypt(
    SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
    secretKey: SecretKey(keyBytes),
  );
  return decrypted is Uint8List ? decrypted : Uint8List.fromList(decrypted);
}

/// Isolate entry points kept for callers that offload a single chunk.
Future<Uint8List> encryptWorkerTopLevel(List<dynamic> args) => encryptChunkBytes(
      args[0] as Uint8List,
      args[1] as List<int>,
      args[2] as int,
      args[3] as bool,
    );

Future<Uint8List> decryptWorkerTopLevel(List<dynamic> args) =>
    decryptChunkBytes(args[0] as Uint8List, args[1] as List<int>);

void _cryptoPoolWorkerMain(SendPort readyPort) {
  final inbox = ReceivePort();
  readyPort.send(inbox.sendPort);

  inbox.listen((dynamic message) async {
    if (message is! List) return;
    final id = message[0] as int;
    final op = message[1] as int;
    final payload = message[2] as TransferableTypedData;
    final key = message[3] as List<int>;
    final sequence = message[4] as int;
    final isSender = message[5] as bool;
    final reply = message[6] as SendPort;

    final bytes = payload.materialize().asUint8List();
    try {
      final out = op == 0
          ? await encryptChunkBytes(bytes, key, sequence, isSender)
          : await decryptChunkBytes(bytes, key);
      reply.send(<dynamic>[id, TransferableTypedData.fromList([out])]);
    } catch (_) {
      reply.send(<dynamic>[id, null]);
    }
  });
}

class _PoolWorker {
  final ReceivePort replies = ReceivePort();
  final ReceivePort exitPort = ReceivePort();
  final ReceivePort errorPort = ReceivePort();
  final Map<int, Completer<Uint8List>> pending = {};
  Isolate? isolate;
  SendPort? inbox;
  int load = 0;
  bool disposed = false;
}

/// A small pool of long-lived crypto isolates.
///
/// Buffers are copied explicitly before being transferred: handing a
/// [TransferableTypedData] built from a *view* over a reused read buffer can
/// detach that buffer, which silently corrupted an earlier attempt at this.
class CryptoPool {
  CryptoPool._();
  static final CryptoPool instance = CryptoPool._();

  final List<_PoolWorker> _workers = [];
  Future<void>? _startup;
  bool _starting = false;
  int _generation = 0;
  int _nextId = 1;

  Future<void> _ensureStarted() {
    if (_workers.isNotEmpty) return Future.value();
    return _startup ??= _start(_generation);
  }

  /// Starts the isolates ahead of the first chunk.
  Future<void> warmUp() => _ensureStarted();

  void _teardownWorker(_PoolWorker worker, Object error) {
    if (worker.disposed) return;
    worker.disposed = true;
    _workers.remove(worker);
    final pendingEntries = worker.pending.values.toList();
    worker.pending.clear();
    worker.load = 0;
    for (final completer in pendingEntries) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    try {
      worker.isolate?.kill(priority: Isolate.immediate);
    } catch (_) {}
    worker.isolate = null;
    worker.inbox = null;
    worker.replies.close();
    worker.exitPort.close();
    worker.errorPort.close();
    if (_workers.isEmpty && !_starting) {
      _startup = null;
    }
  }

  Future<void> _start(int generation) async {
    if (_starting) return;
    _starting = true;

    try {
      final size = _workerCount();
      for (var i = 0; i < size; i++) {
        if (generation != _generation) break;
        final worker = _PoolWorker();
        final ready = Completer<SendPort>();

        worker.replies.listen((dynamic message) {
          if (message is SendPort) {
            if (!ready.isCompleted) ready.complete(message);
            return;
          }
          if (message is! List) return;
          final id = message[0] as int;
          final data =
              message.length > 1 ? message[1] as TransferableTypedData? : null;
          final completer = worker.pending.remove(id);
          if (completer == null || completer.isCompleted) return;
          if (data == null) {
            completer.completeError(StateError('crypto worker failed'));
          } else {
            completer.complete(data.materialize().asUint8List());
          }
        });

        worker.exitPort.listen((_) {
          final err = StateError('crypto worker $i exited unexpectedly');
          if (!ready.isCompleted) ready.completeError(err);
          _teardownWorker(worker, err);
        });

        worker.errorPort.listen((dynamic errPayload) {
          final err = StateError('crypto worker $i error: $errPayload');
          if (!ready.isCompleted) ready.completeError(err);
          _teardownWorker(worker, err);
        });

        try {
          worker.isolate = await Isolate.spawn(
            _cryptoPoolWorkerMain,
            worker.replies.sendPort,
            onExit: worker.exitPort.sendPort,
            onError: worker.errorPort.sendPort,
            debugName: 'omda-crypto-$i',
          );
          if (generation != _generation) {
            _teardownWorker(worker, StateError('crypto pool shut down'));
            break;
          }
          worker.inbox = await ready.future.timeout(
            const Duration(seconds: 5),
            onTimeout: () =>
                throw TimeoutException('crypto worker $i did not start'),
          );
          if (generation != _generation || worker.disposed) {
            _teardownWorker(worker, StateError('crypto pool shut down'));
            break;
          }
          _workers.add(worker);
        } catch (e) {
          _teardownWorker(worker, e);
        }
      }
    } finally {
      _starting = false;
      if (_workers.isEmpty) {
        _startup = null;
      }
    }
  }

  /// Kills all worker isolates and fails any pending requests.
  void shutdown() {
    _generation++;
    _starting = false;
    _startup = null;
    final snapshot = List<_PoolWorker>.from(_workers);
    for (final w in snapshot) {
      _teardownWorker(w, StateError('crypto pool shut down'));
    }
    _workers.clear();
  }

  void dispose() => shutdown();

  int _workerCount() {
    int cores;
    try {
      cores = Platform.numberOfProcessors;
    } catch (_) {
      cores = 2;
    }
    if (cores <= 2) return 2;
    return cores >= 8 ? 4 : cores - 1;
  }

  _PoolWorker? _leastLoaded() {
    if (_workers.isEmpty) return null;
    _PoolWorker best = _workers.first;
    for (final w in _workers) {
      if (w.load < best.load) best = w;
    }
    return best;
  }

  Future<Uint8List> submit({
    required bool encrypt,
    required Uint8List data,
    required List<int> keyBytes,
    int sequenceNumber = 0,
    bool isSender = true,
  }) async {
    await _ensureStarted();
    final worker = _leastLoaded();
    if (worker == null || worker.inbox == null || worker.disposed) {
      // No pool available: fall back to doing the work right here.
      return encrypt
          ? encryptChunkBytes(data, keyBytes, sequenceNumber, isSender)
          : decryptChunkBytes(data, keyBytes);
    }

    final id = _nextId++;
    final completer = Completer<Uint8List>();
    worker.pending[id] = completer;
    worker.load++;

    // Explicit copy: see the class comment.
    final safeCopy = Uint8List.fromList(data);
    try {
      worker.inbox!.send(<dynamic>[
        id,
        encrypt ? 0 : 1,
        TransferableTypedData.fromList([safeCopy]),
        keyBytes,
        sequenceNumber,
        isSender,
        worker.replies.sendPort,
      ]);
    } catch (e) {
      worker.pending.remove(id);
      if (worker.load > 0) worker.load--;
      _teardownWorker(worker, e);
      return encrypt
          ? encryptChunkBytes(data, keyBytes, sequenceNumber, isSender)
          : decryptChunkBytes(data, keyBytes);
    }

    return completer.future.whenComplete(() {
      if (worker.load > 0) worker.load--;
    });
  }
}
