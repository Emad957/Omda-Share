import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../../core/logger.dart';

class ChunkReceiver {
  final String destinationPath;
  final int expectedSize;
  final String? expectedSha256;

  RandomAccessFile? _raf;
  int _bytesWritten = 0;
  /// Bytes already on disk when this receiver opened (resume prefix).
  int _baseBytes = 0;
  /// Bytes actually received and written in this run. Tracking the sum rather
  /// than the highest offset matters: with parallel range writers the last
  /// range can finish while an earlier range still has a hole.
  int _receivedBytes = 0;
  bool _isOpen = false;
  int _inFlightWrites = 0;
  bool _isClosing = false;
  bool _isFinalizing = false;
  bool _isAborted = false;
  bool _hasSparseGaps = false;
  bool _checkResumeCalled = false;
  bool _resumeApproved = false;
  bool _isResuming = false;

  // Queue to synchronize concurrent writes from parallel data channels
  Future<void> _writeQueue = Future.value();

  ChunkReceiver({
    required this.destinationPath,
    required this.expectedSize,
    this.expectedSha256,
  });

  String get partFilePath => '$destinationPath.part';
  int get bytesWritten => _bytesWritten;
  bool get isOpen => _isOpen;

  Future<int> checkResumeOffset() async {
    _checkResumeCalled = true;
    final partFile = File(partFilePath);
    if (await partFile.exists()) {
      final len = await partFile.length();
      if (len > 0 && len <= expectedSize) {
        _bytesWritten = len;
        _resumeApproved = true;
        AppLogger.info('Found existing partial file for $destinationPath with $len bytes');
        return len;
      }
      if (len > expectedSize) {
        AppLogger.warning(
          'Deleting oversized partial file for $destinationPath ($len > $expectedSize bytes)',
        );
        try {
          await partFile.delete();
        } catch (e) {
          AppLogger.warning('Could not delete oversized .part file $partFilePath: $e');
        }
      }
    }
    _bytesWritten = 0;
    _resumeApproved = false;
    return 0;
  }

  Future<void> open({bool truncateIfNotResuming = false}) async {
    if (_isAborted || _isFinalizing) return;
    if (_isOpen && _raf != null) return;

    final dir = Directory(File(destinationPath).parent.path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final partFile = File(partFilePath);
    final rawExisting = await partFile.exists() ? await partFile.length() : 0;
    final shouldTruncate = truncateIfNotResuming ||
        rawExisting > expectedSize ||
        (_checkResumeCalled && !_resumeApproved);
    final existing = shouldTruncate ? 0 : rawExisting;
    _bytesWritten = existing;
    _baseBytes = existing;
    _isResuming = existing > 0;

    // A fresh file is opened with random access so parallel range writers can
    // seek. Append mode ignores setPosition on Windows, which silently
    // corrupted large transfers; it is only safe for a resumed file, where the
    // sender writes sequentially from the resume offset.
    _raf = await partFile.open(
      mode: existing == 0 ? FileMode.write : FileMode.append,
    );
    _isClosing = false;
    _isOpen = true;
    AppLogger.info('ChunkReceiver opened for $destinationPath (existing: $_bytesWritten / $expectedSize bytes, resuming: $_isResuming)');
  }

  Future<void> writeChunk({
    required int offset,
    required Uint8List data,
  }) {
    if (_isAborted || _isFinalizing) {
      return Future.value();
    }
    _inFlightWrites++;
    final completer = Completer<void>();

    _writeQueue = _writeQueue.catchError((_) {}).then((_) async {
      try {
        if (_isAborted || _isFinalizing) {
          // The file is already aborted or finalized; a late duplicate chunk
          // must not reopen it (that is what made the rename fail on Windows).
          AppLogger.warning(
            'Ignoring chunk for $destinationPath: receiver already ${_isAborted ? "aborted" : "finalized"}',
          );
          if (!completer.isCompleted) completer.complete();
          return;
        }
        if (!_isOpen || _raf == null) {
          await open();
        }
        if (_isAborted || _isFinalizing || _raf == null) {
          if (!completer.isCompleted) completer.complete();
          return;
        }

        if (_isResuming) {
          if (offset != _bytesWritten) {
            throw StateError(
              'Out-of-order chunk on resumed file $destinationPath: offset=$offset expected=$_bytesWritten',
            );
          }
        } else {
          if (offset > _bytesWritten) {
            _hasSparseGaps = true;
          }
          _raf!.setPositionSync(offset);
        }
        _raf!.writeFromSync(data);

        final endPos = offset + data.length;
        if (endPos > _bytesWritten) {
          _bytesWritten = endPos;
        }
        _receivedBytes += data.length;
        completer.complete();
      } catch (e, st) {
        AppLogger.error('Error writing chunk at offset $offset for $destinationPath', e, st);
        if (!completer.isCompleted) completer.completeError(e, st);
      } finally {
        _inFlightWrites--;
      }
    });

    return completer.future;
  }

  Future<bool> finalizeFile({String? sha256Override, Duration? timeout}) async {
    try {
      if (_isAborted) return false;
      AppLogger.info('finalizeFile entry: _bytesWritten=$_bytesWritten, inFlight=$_inFlightWrites, expectedSize=$expectedSize');

      // Wait for the queued writes to land instead of polling with a delay:
      // the queue future completes exactly when the last write finished.
      await _writeQueue.catchError((_) {});
      // Chunks can still be sitting in the socket stream when the sender says
      // "file complete", so keep waiting (without wasted delay once done) until
      // every expected byte has been written.
      // Generous dynamic timeout based on file size ensures large files (1.5GB+) never abort early.
      final effectiveTimeout = timeout ??
          Duration(seconds: math.max(60, (expectedSize / (10 * 1024 * 1024)).ceil()));
      final deadline = DateTime.now().add(effectiveTimeout);
      while (!_isAborted &&
          (_baseBytes + _receivedBytes < expectedSize || _inFlightWrites > 0) &&
          DateTime.now().isBefore(deadline)) {
        await Future.delayed(const Duration(milliseconds: 4));
      }

      if (_isAborted) {
        await _safeCloseRaf();
        return false;
      }

      _isFinalizing = true;
      if (_raf != null) {
        await _safeCloseRaf();
      } else if (_baseBytes + _receivedBytes >= expectedSize &&
          !await File(partFilePath).exists()) {
        // A zero-byte file never receives a chunk, so create it here.
        await File(partFilePath).create(recursive: true);
      }

      final partFile = File(partFilePath);
      if (!await partFile.exists()) {
        AppLogger.error('Part file does not exist: $partFilePath');
        return false;
      }

      if (_baseBytes + _receivedBytes < expectedSize) {
        AppLogger.error(
          'Incomplete transfer for $destinationPath: received ${_baseBytes + _receivedBytes} of $expectedSize bytes (possible sparse hole from dropped chunk)',
        );
        try {
          await partFile.delete();
        } catch (_) {}
        return false;
      }

      final actualSize = await partFile.length();
      final effectiveSha = (sha256Override != null && sha256Override.isNotEmpty)
          ? sha256Override
          : expectedSha256;
      AppLogger.info('finalizeFile: partFile length is $actualSize, expectedSha256="$effectiveSha"');
      if (actualSize != expectedSize) {
        AppLogger.error('Size mismatch for $destinationPath: expected $expectedSize, got $actualSize');
        try {
          await partFile.delete();
        } catch (_) {}
        return false;
      }

      // Verify SHA-256 if provided (runs in background isolate for large files to avoid UI stalls)
      if (effectiveSha != null && effectiveSha.isNotEmpty) {
        AppLogger.info('Verifying SHA-256 for $destinationPath ($actualSize bytes)...');
        final actualSha = await _computeSha256(partFilePath, actualSize);
        AppLogger.info('finalizeFile: actualSha is $actualSha');

        if (actualSha.toLowerCase() != effectiveSha.toLowerCase()) {
          AppLogger.error('Checksum verification failed for $destinationPath! Expected: $effectiveSha, Actual: $actualSha');
          try {
            await partFile.delete();
          } catch (_) {}
          return false;
        }
        AppLogger.info('Checksum verified successfully for $destinationPath');
      }

      // Rename .part to destination
      final destFile = File(destinationPath);
      if (await destFile.exists()) {
        try {
          await destFile.delete();
        } catch (e) {
          AppLogger.warning('Could not delete existing target file $destinationPath: $e');
        }
      }

      try {
        await partFile.rename(destinationPath);
        AppLogger.info('Renamed .part to $destinationPath');
      } catch (e) {
        AppLogger.warning('Direct rename failed on $destinationPath, retrying with copy/delete: $e');
        await Future.delayed(const Duration(milliseconds: 50));
        try {
          await partFile.copy(destinationPath);
          await partFile.delete();
          AppLogger.info('Copied and deleted .part to $destinationPath');
        } catch (copyErr, st) {
          AppLogger.error('Failed to finalize file via copy/delete for $destinationPath', copyErr, st);
          return false;
        }
      }

      return true;
    } catch (err, st) {
      AppLogger.error('finalizeFile UNHANDLED ERROR in $destinationPath', err, st);
      return false;
    }
  }

  static Future<String> _computeSha256(String path, int size) async {
    if (size > 5 * 1024 * 1024) {
      // Run heavy full-file hashing in background worker isolate to prevent UI thread stutter
      return await Isolate.run(() async {
        final digest = await File(path).openRead().transform(sha256).single;
        return digest.toString();
      });
    }
    final digest = await File(path).openRead().transform(sha256).single;
    return digest.toString();
  }

  Future<void> _safeCloseRaf() async {
    if (_isClosing || _raf == null) return;
    _isClosing = true;
    final handle = _raf!;
    _raf = null;
    _isOpen = false;
    try {
      AppLogger.info('Safe closing RandomAccessFile for $destinationPath');
      await handle.close();
      AppLogger.info('Closed RandomAccessFile for $destinationPath');
    } catch (e) {
      AppLogger.warning('Error in _safeCloseRaf for $destinationPath: $e');
    }
  }

  Future<void> abort() async {
    if (_isFinalizing) return;
    _isAborted = true;
    await _writeQueue.catchError((_) {});
    await _safeCloseRaf();
    // If parallel range writes left sparse holes in the .part file, resuming
    // linearly from file.length() would silently corrupt the file on retry.
    if (_hasSparseGaps) {
      try {
        final partFile = File(partFilePath);
        if (await partFile.exists()) {
          await partFile.delete();
          AppLogger.info('Deleted incomplete sparse .part file for $destinationPath');
        }
      } catch (e) {
        AppLogger.warning('Could not delete sparse .part file $partFilePath: $e');
      }
    }
  }
}
