import 'dart:convert';
import 'dart:typed_data';

enum PacketType {
  handshakeRequest(0x01),
  handshakeResponse(0x02),
  manifestRequest(0x03),
  manifestResponse(0x04),
  chunkData(0x05),
  chunkAck(0x06),
  fileComplete(0x07),
  fileVerified(0x08),
  transferComplete(0x09),
  cancelTransfer(0x0A),
  clipboardText(0x0B),
  keepAlive(0x0C),
  transferProgress(0x0D),
  pauseTransfer(0x0E),
  resumeTransfer(0x0F),
  reverseConnectAck(0x10),
  /// Sent by a device that scanned our QR and wants us to send it files.
  transferRequest(0x13),
  dataChannelJoin(0x12),
  speedTestRequest(0x20),
  speedTestData(0x21),
  speedTestComplete(0x22),
  upgrade5GhzRequest(0x23),
  upgrade5GhzResponse(0x24),
  pairRoomRequest(0x25),
  pairRoomResponse(0x26),
  pairRoomDisconnect(0x27),
  openReceiveQr(0x28),
  encryptedChunkData(0x15);

  final int code;
  const PacketType(this.code);

  static PacketType? fromCode(int code) {
    for (final t in PacketType.values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

class ProtocolPacket {
  static const int magicByte = 0x53; // 'S' for OmdaShare
  static const int headerSize = 6; // magic(1) + type(1) + length(4)
  static const int maxPayloadBytes = 16 * 1024 * 1024; // 16 MB safety cap

  static Uint8List _encodeValidatedFileId(String fileId) {
    final fileIdBytes = utf8.encode(fileId);
    if (fileIdBytes.length > 255) {
      throw ArgumentError.value(
        fileId,
        'fileId',
        'UTF-8 length ${fileIdBytes.length} exceeds 255-byte protocol limit',
      );
    }
    return Uint8List.fromList(fileIdBytes);
  }

  final PacketType type;
  final Uint8List payload;

  const ProtocolPacket({
    required this.type,
    required this.payload,
  });

  /// Factory for JSON payloads
  factory ProtocolPacket.fromJson(PacketType type, Map<String, dynamic> json) {
    final bytes = utf8.encode(jsonEncode(json));
    return ProtocolPacket(
      type: type,
      payload: Uint8List.fromList(bytes),
    );
  }

  /// Parses payload as JSON
  Map<String, dynamic> get asJson {
    final str = utf8.decode(payload);
    return jsonDecode(str) as Map<String, dynamic>;
  }

  /// Encodes this packet into a wire-framed byte buffer:
  /// [magic: 1B][type: 1B][payloadLength: 4B uint32 BE][payload]
  Uint8List toBytes() {
    final data = Uint8List(headerSize + payload.length);
    final bd = ByteData.sublistView(data);

    bd.setUint8(0, magicByte);
    bd.setUint8(1, type.code);
    bd.setUint32(2, payload.length, Endian.big);
    data.setRange(headerSize, headerSize + payload.length, payload);

    return data;
  }

  /// Factory for building CHUNK_DATA payload:
  /// [fileIdLen: 1B][fileId: N bytes][offset: 8B uint64 BE][chunkLen: 4B uint32 BE][rawChunkData]
  static ProtocolPacket createChunkPacket({
    required String fileId,
    required int offset,
    required Uint8List chunkData,
  }) {
    final fileIdBytes = _encodeValidatedFileId(fileId);
    final headerLen = 1 + fileIdBytes.length + 8 + 4;
    final payload = Uint8List(headerLen + chunkData.length);
    final bd = ByteData.sublistView(payload);

    bd.setUint8(0, fileIdBytes.length);
    payload.setRange(1, 1 + fileIdBytes.length, fileIdBytes);

    final offsetPos = 1 + fileIdBytes.length;
    bd.setUint64(offsetPos, offset, Endian.big);
    bd.setUint32(offsetPos + 8, chunkData.length, Endian.big);

    payload.setRange(headerLen, headerLen + chunkData.length, chunkData);

    return ProtocolPacket(
      type: PacketType.chunkData,
      payload: payload,
    );
  }

  /// Factory for building ENCRYPTED_CHUNK_DATA payload:
  /// [fileIdLen: 1B][fileId: N bytes][offset: 8B uint64 BE][encryptedBytes]
  static ProtocolPacket createEncryptedChunkPacket({
    required String fileId,
    required int offset,
    required Uint8List encryptedData,
  }) {
    final fileIdBytes = _encodeValidatedFileId(fileId);
    final headerLen = 1 + fileIdBytes.length + 8;
    final payload = Uint8List(headerLen + encryptedData.length);
    final bd = ByteData.sublistView(payload);

    bd.setUint8(0, fileIdBytes.length);
    payload.setRange(1, 1 + fileIdBytes.length, fileIdBytes);

    final offsetPos = 1 + fileIdBytes.length;
    bd.setUint64(offsetPos, offset, Endian.big);
    payload.setRange(headerLen, headerLen + encryptedData.length, encryptedData);

    return ProtocolPacket(
      type: PacketType.encryptedChunkData,
      payload: payload,
    );
  }

  /// Builds the finished ENCRYPTED_CHUNK_DATA frame in one allocation.
  ///
  /// [createEncryptedChunkPacket] followed by [toBytes] copies a megabyte twice
  /// per chunk; streaming straight into the wire frame removes both copies.
  static Uint8List encodeEncryptedChunkFrame({
    required String fileId,
    required int offset,
    required Uint8List encryptedData,
  }) {
    final fileIdBytes = _encodeValidatedFileId(fileId);
    final payloadLen = 1 + fileIdBytes.length + 8 + encryptedData.length;
    final frame = Uint8List(headerSize + payloadLen);
    final bd = ByteData.sublistView(frame);

    bd.setUint8(0, magicByte);
    bd.setUint8(1, PacketType.encryptedChunkData.code);
    bd.setUint32(2, payloadLen, Endian.big);

    var pos = headerSize;
    frame[pos] = fileIdBytes.length;
    pos += 1;
    frame.setRange(pos, pos + fileIdBytes.length, fileIdBytes);
    pos += fileIdBytes.length;
    bd.setUint64(pos, offset, Endian.big);
    pos += 8;
    frame.setRange(pos, pos + encryptedData.length, encryptedData);
    return frame;
  }

  /// Builds the finished ENCRYPTED_CHUNK_DATA frame directly from separate
  /// [nonce] and [ciphertextAndTag] slices so callers avoid concatenating into
  /// an intermediate 1 MB buffer before framing.
  static Uint8List encodeEncryptedChunkFrameParts({
    required String fileId,
    required int offset,
    required Uint8List nonce,
    required Uint8List ciphertextAndTag,
  }) {
    final fileIdBytes = _encodeValidatedFileId(fileId);
    final payloadLen =
        1 + fileIdBytes.length + 8 + nonce.length + ciphertextAndTag.length;
    final frame = Uint8List(headerSize + payloadLen);
    final bd = ByteData.sublistView(frame);

    bd.setUint8(0, magicByte);
    bd.setUint8(1, PacketType.encryptedChunkData.code);
    bd.setUint32(2, payloadLen, Endian.big);

    var pos = headerSize;
    frame[pos] = fileIdBytes.length;
    pos += 1;
    frame.setRange(pos, pos + fileIdBytes.length, fileIdBytes);
    pos += fileIdBytes.length;
    bd.setUint64(pos, offset, Endian.big);
    pos += 8;
    frame.setRange(pos, pos + nonce.length, nonce);
    pos += nonce.length;
    frame.setRange(pos, pos + ciphertextAndTag.length, ciphertextAndTag);
    return frame;
  }

  /// Same, for the unencrypted CHUNK_DATA frame.
  static Uint8List encodeChunkFrame({
    required String fileId,
    required int offset,
    required Uint8List chunkData,
  }) {
    final fileIdBytes = _encodeValidatedFileId(fileId);
    final payloadLen = 1 + fileIdBytes.length + 8 + 4 + chunkData.length;
    final frame = Uint8List(headerSize + payloadLen);
    final bd = ByteData.sublistView(frame);

    bd.setUint8(0, magicByte);
    bd.setUint8(1, PacketType.chunkData.code);
    bd.setUint32(2, payloadLen, Endian.big);

    var pos = headerSize;
    frame[pos] = fileIdBytes.length;
    pos += 1;
    frame.setRange(pos, pos + fileIdBytes.length, fileIdBytes);
    pos += fileIdBytes.length;
    bd.setUint64(pos, offset, Endian.big);
    pos += 8;
    bd.setUint32(pos, chunkData.length, Endian.big);
    pos += 4;
    frame.setRange(pos, pos + chunkData.length, chunkData);
    return frame;
  }

  /// Decodes a CHUNK_DATA payload
  static ChunkPayload decodeChunkPayload(Uint8List payload) {
    if (payload.isEmpty) {
      throw const FormatException('Empty CHUNK_DATA payload');
    }
    final bd = ByteData.sublistView(payload);
    final fileIdLen = bd.getUint8(0);
    final offsetPos = 1 + fileIdLen;
    final headerLen = offsetPos + 12;
    if (payload.length < headerLen) {
      throw FormatException(
        'Truncated CHUNK_DATA header: ${payload.length} < $headerLen',
      );
    }

    final fileId = utf8.decode(payload.sublist(1, offsetPos));
    final offset = bd.getUint64(offsetPos, Endian.big);
    if (offset < 0) {
      throw const FormatException('Invalid negative CHUNK_DATA offset');
    }
    final chunkLen = bd.getUint32(offsetPos + 8, Endian.big);
    if (headerLen + chunkLen > payload.length) {
      throw FormatException(
        'CHUNK_DATA length out of bounds: ${headerLen + chunkLen} > ${payload.length}',
      );
    }

    final chunkData = Uint8List.sublistView(payload, headerLen, headerLen + chunkLen);

    return ChunkPayload(
      fileId: fileId,
      offset: offset,
      data: chunkData,
    );
  }

  /// Decodes an ENCRYPTED_CHUNK_DATA payload
  static EncryptedChunkPayload decodeEncryptedChunkPayload(Uint8List payload) {
    if (payload.isEmpty) {
      throw const FormatException('Empty ENCRYPTED_CHUNK_DATA payload');
    }
    final bd = ByteData.sublistView(payload);
    final fileIdLen = bd.getUint8(0);
    final offsetPos = 1 + fileIdLen;
    final headerLen = offsetPos + 8;
    if (payload.length < headerLen) {
      throw FormatException(
        'Truncated ENCRYPTED_CHUNK_DATA header: ${payload.length} < $headerLen',
      );
    }

    final fileId = utf8.decode(payload.sublist(1, offsetPos));
    final offset = bd.getUint64(offsetPos, Endian.big);
    if (offset < 0) {
      throw const FormatException(
        'Invalid negative ENCRYPTED_CHUNK_DATA offset',
      );
    }

    final encryptedData = Uint8List.sublistView(payload, headerLen);

    return EncryptedChunkPayload(
      fileId: fileId,
      offset: offset,
      encryptedData: encryptedData,
    );
  }
}

class ChunkPayload {
  final String fileId;
  final int offset;
  final Uint8List data;

  ChunkPayload({
    required this.fileId,
    required this.offset,
    required this.data,
  });
}

class EncryptedChunkPayload {
  final String fileId;
  final int offset;
  final Uint8List encryptedData;

  EncryptedChunkPayload({
    required this.fileId,
    required this.offset,
    required this.encryptedData,
  });
}

/// Robust stream decoder that buffers incoming fragmented TCP bytes and emits
/// complete [ProtocolPacket]s.
///
/// It keeps one growable buffer and a read offset, so a packet split across
/// many socket reads costs one copy of its payload instead of re-copying the
/// whole backlog on every read (which was O(n²) and the main source of GC
/// pressure while receiving large files).
class PacketStreamDecoder {
  Uint8List _buffer = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;

  void _ensureCapacity(int extra) {
    final needed = (_end - _start) + extra;
    if (needed <= _buffer.length) return;
    var capacity = _buffer.isEmpty ? 64 * 1024 : _buffer.length;
    while (capacity < needed) {
      capacity *= 2;
    }
    final grown = Uint8List(capacity);
    grown.setRange(0, _end - _start, _buffer, _start);
    _end -= _start;
    _start = 0;
    _buffer = grown;
  }

  /// Moves any incomplete tail back to the front of the buffer.
  void _compact() {
    if (_start == 0) return;
    final remaining = _end - _start;
    if (remaining > 0) {
      _buffer.setRange(0, remaining, _buffer, _start);
    }
    _start = 0;
    _end = remaining;
    // Let a huge buffer shrink again once the burst is over.
    if (_buffer.length > 4 * 1024 * 1024 && remaining < 64 * 1024) {
      final shrunk = Uint8List(64 * 1024);
      shrunk.setRange(0, remaining, _buffer, 0);
      _buffer = shrunk;
    }
  }

  /// Feeds incoming TCP bytes and yields any parsed packets.
  List<ProtocolPacket> feed(List<int> incomingBytes) {
    _ensureCapacity(incomingBytes.length);
    _buffer.setRange(_end, _end + incomingBytes.length, incomingBytes);
    _end += incomingBytes.length;

    final packets = <ProtocolPacket>[];
    final bd = ByteData.sublistView(_buffer);

    while (true) {
      final available = _end - _start;
      if (available < ProtocolPacket.headerSize) break;

      if (_buffer[_start] != ProtocolPacket.magicByte) {
        // Resynchronise on the next frame marker instead of dropping it all.
        var nextMagic = -1;
        for (var i = _start + 1; i < _end; i++) {
          if (_buffer[i] == ProtocolPacket.magicByte) {
            nextMagic = i;
            break;
          }
        }
        if (nextMagic == -1) {
          _start = _end;
          break;
        }
        _start = nextMagic;
        continue;
      }

      final type = PacketType.fromCode(_buffer[_start + 1]);
      final payloadLen = bd.getUint32(_start + 2, Endian.big);
      if (type == null || payloadLen > ProtocolPacket.maxPayloadBytes) {
        // Invalid type or absurd length means this 0x53 was not a real frame
        // header; skip 1 byte and keep resynchronizing instead of stalling/OOM.
        _start += 1;
        continue;
      }

      final totalPacketSize = ProtocolPacket.headerSize + payloadLen;
      if (available < totalPacketSize) break;

      final payload = Uint8List.fromList(
        Uint8List.sublistView(
          _buffer,
          _start + ProtocolPacket.headerSize,
          _start + totalPacketSize,
        ),
      );
      packets.add(ProtocolPacket(type: type, payload: payload));
      _start += totalPacketSize;
    }

    _compact();
    return packets;
  }

  void clear() {
    _start = 0;
    _end = 0;
  }
}
