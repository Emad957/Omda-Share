import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:omdashare/domain/models/protocol_packet.dart';

/// Micro-benchmark for the receive-side stream decoder.
///
/// Not part of the normal suite (no `_test.dart` suffix on purpose): run it with
///   flutter test test/decoder_bench_tool.dart
///
/// The old decoder re-copied its entire backlog on every socket read, which is
/// O(n²) for a 1 MB packet arriving in 64 KB pieces. This compares that shape
/// against the current single-buffer decoder.
class _LegacyDecoder {
  final List<int> _pending = [];

  List<int> feed(List<int> incoming) {
    _pending.addAll(incoming);
    final out = <int>[];
    while (true) {
      if (_pending.length < ProtocolPacket.headerSize) break;
      final bd = ByteData.sublistView(Uint8List.fromList(_pending));
      final payloadLen = bd.getUint32(2, Endian.big);
      final total = ProtocolPacket.headerSize + payloadLen;
      if (_pending.length < total) break;
      out.add(total);
      _pending.removeRange(0, total);
    }
    return out;
  }
}

void main() {
  test('decoder throughput', () {
    const packetCount = 8; // 8 x 1 MB
    const packetSize = 1024 * 1024;
    const fragment = 64 * 1024;

    final packet = ProtocolPacket(
      type: PacketType.encryptedChunkData,
      payload: Uint8List(packetSize),
    ).toBytes();

    for (final entry in {'legacy': false, 'current': true}.entries) {
      final decoder = PacketStreamDecoder();
      final legacy = _LegacyDecoder();
      var packets = 0;

      final sw = Stopwatch()..start();
      for (var p = 0; p < packetCount; p++) {
        for (var off = 0; off < packet.length; off += fragment) {
          final end =
              (off + fragment < packet.length) ? off + fragment : packet.length;
          final piece = Uint8List.sublistView(packet, off, end);
          if (entry.value) {
            packets += decoder.feed(piece).length;
          } else {
            packets += legacy.feed(piece).length;
          }
        }
      }
      sw.stop();

      final mb = packetCount * packetSize / (1024 * 1024);
      final seconds = sw.elapsedMicroseconds / 1e6;
      // ignore: avoid_print
      print('${entry.key.padRight(8)} ${mb.toStringAsFixed(0)} MB  '
          '${seconds.toStringAsFixed(3)} s  '
          '${(mb / seconds).toStringAsFixed(1)} MB/s  '
          'packets=$packets');
      expect(packets, packetCount);
    }
  });
}
