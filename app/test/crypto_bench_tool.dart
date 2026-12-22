import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/core/crypto_pool.dart';

/// A/B benchmark for the per-chunk crypto path.
///
/// Run with:  flutter test test/crypto_bench_tool.dart
///
/// Compares the current approach (a fresh isolate per chunk via
/// `Isolate.run`) against a pool of long-lived workers, sequentially and with
/// four chunks in flight (the shape used by parallel file streams).
void main() {
  test('crypto throughput: isolate-per-chunk vs worker pool', () async {
    const chunkSize = 1024 * 1024;
    const chunks = 48;
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final plaintext = Uint8List(chunkSize);
    for (var i = 0; i < chunkSize; i += 4096) {
      plaintext[i] = i & 0xFF;
    }

    Future<double> runSequential({required bool pool}) async {
      final sw = Stopwatch()..start();
      for (var i = 0; i < chunks; i++) {
        final out = pool
            ? await CryptoPool.instance.submit(
                encrypt: true,
                data: plaintext,
                keyBytes: key,
                sequenceNumber: i,
              )
            : await Isolate.run(
                () => encryptWorkerTopLevel([plaintext, key, i, true]),
              );
        expect(out.length, chunkSize + 28);
      }
      sw.stop();
      return chunks / (sw.elapsedMicroseconds / 1e6);
    }

    Future<double> runParallel({required bool pool, int width = 4}) async {
      final sw = Stopwatch()..start();
      var next = 0;
      Future<void> worker() async {
        while (true) {
          final i = next++;
          if (i >= chunks) return;
          final out = pool
              ? await CryptoPool.instance.submit(
                  encrypt: true,
                  data: plaintext,
                  keyBytes: key,
                  sequenceNumber: i,
                )
              : await Isolate.run(
                  () => encryptWorkerTopLevel([plaintext, key, i, true]),
                );
          expect(out.length, chunkSize + 28);
        }
      }

      await Future.wait(List.generate(width, (_) => worker()));
      sw.stop();
      return chunks / (sw.elapsedMicroseconds / 1e6);
    }

    // Warm up so JIT time does not land on the first mode measured.
    await runSequential(pool: false);
    await CryptoPool.instance.warmUp();

    final results = <String, double>{};
    results['isolate/seq  '] = await runSequential(pool: false);
    results['pool/seq     '] = await runSequential(pool: true);
    results['isolate/x4   '] = await runParallel(pool: false);
    results['pool/x4      '] = await runParallel(pool: true);

    for (final entry in results.entries) {
      // ignore: avoid_print
      print('${entry.key} ${entry.value.toStringAsFixed(1)} MB/s');
    }

    // Correctness: a pooled decrypt must return the original bytes.
    final encrypted = await CryptoPool.instance.submit(
      encrypt: true,
      data: plaintext,
      keyBytes: key,
      sequenceNumber: 7,
    );
    final decrypted = await CryptoPool.instance.submit(
      encrypt: false,
      data: encrypted,
      keyBytes: key,
    );
    expect(decrypted.length, chunkSize);
    expect(decrypted[4096], plaintext[4096]);
  });
}
