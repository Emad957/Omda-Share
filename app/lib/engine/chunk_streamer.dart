import 'dart:io';
import 'dart:typed_data';
import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import '../../core/constants.dart';
import '../../core/logger.dart';

class ChunkStreamer {
  final String filePath;
  final int chunkSize;
  final int startOffset;

  RandomAccessFile? _raf;
  int _currentOffset = 0;
  int _fileLength = 0;
  Uint8List? _reusableBuffer;

  // Incremental SHA-256 calculation
  final AccumulatorSink<Digest> _shaSink = AccumulatorSink<Digest>();
  late final Sink<List<int>> _shaInput;
  bool _isShaClosed = false;

  ChunkStreamer({
    required this.filePath,
    this.chunkSize = AppConstants.defaultChunkSize,
    this.startOffset = 0,
  }) {
    _shaInput = sha256.startChunkedConversion(_shaSink);
  }

  int get currentOffset => _currentOffset;
  int get fileLength => _fileLength;
  bool get isFinished => _currentOffset >= _fileLength;

  Future<void> open() async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('File not found for streaming', filePath);
    }

    _fileLength = await file.length();
    _raf = await file.open(mode: FileMode.read);

    if (startOffset >= _fileLength) {
      _currentOffset = _fileLength;
      AppLogger.info('Resuming file $filePath at EOF ($startOffset / $_fileLength) — zero chunks to send');
    } else if (startOffset > 0) {
      _currentOffset = startOffset;
      await _raf!.setPosition(startOffset);
      AppLogger.info('Resuming file $filePath from offset $startOffset / $_fileLength');
    } else {
      _currentOffset = 0;
    }
  }

  /// Reads the next chunk from disk. Never loads whole file in RAM.
  Future<ChunkReadResult?> readNextChunk() async {
    if (_raf == null) throw StateError('Streamer not opened');
    if (_currentOffset >= _fileLength) return null;

    final remaining = _fileLength - _currentOffset;
    final toRead = remaining < chunkSize ? remaining : chunkSize;

    _reusableBuffer ??= Uint8List(chunkSize);
    final bytesRead = await _raf!.readInto(_reusableBuffer!, 0, toRead);

    if (bytesRead <= 0) return null;

    // Use sublistView to prevent allocating a new 1MB buffer on every chunk
    final chunkData = Uint8List.sublistView(_reusableBuffer!, 0, bytesRead);
    final chunkOffset = _currentOffset;
    _currentOffset += bytesRead;

    // Incremental hash calculation
    if (!_isShaClosed) {
      _shaInput.add(chunkData);
    }

    return ChunkReadResult(
      offset: chunkOffset,
      data: chunkData,
      isLast: _currentOffset >= _fileLength,
    );
  }

  /// Returns the computed SHA-256 digest
  String finalizeSha256() {
    if (!_isShaClosed) {
      _shaInput.close();
      _isShaClosed = true;
    }
    return _shaSink.events.isNotEmpty ? _shaSink.events.single.toString() : '';
  }

  Future<void> close() async {
    if (_raf != null) {
      try {
        await _raf!.close();
      } catch (_) {}
      _raf = null;
    }
    if (!_isShaClosed) {
      _shaInput.close();
      _isShaClosed = true;
    }
  }
}

class ChunkReadResult {
  final int offset;
  final Uint8List data;
  final bool isLast;

  ChunkReadResult({
    required this.offset,
    required this.data,
    required this.isLast,
  });
}
