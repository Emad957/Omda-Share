import 'dart:math';

class FormatUtils {
  static String formatBytes(int bytes, [int decimals = 2]) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    final i = (log(bytes) / log(1024)).floor();
    final clampedIndex = i.clamp(0, suffixes.length - 1);
    final size = bytes / pow(1024, clampedIndex);
    return '${size.toStringAsFixed(decimals)} ${suffixes[clampedIndex]}';
  }

  static String formatSpeed(double bytesPerSec) {
    if (!bytesPerSec.isFinite || bytesPerSec <= 0) return '0.0 MB/s';
    final mbps = bytesPerSec / (1024 * 1024);
    if (mbps < 0.1) {
      final kbps = bytesPerSec / 1024;
      return '${kbps.toStringAsFixed(1)} KB/s';
    }
    return '${mbps.toStringAsFixed(2)} MB/s';
  }

  static String formatDuration(int seconds) {
    if (seconds <= 0) return '0s';
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainingSecs = seconds % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m ${remainingSecs}s';
    } else if (minutes > 0) {
      return '${minutes}m ${remainingSecs}s';
    } else {
      return '${remainingSecs}s';
    }
  }

  static String getFileExtension(String path) {
    final name = getFileName(path);
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  static String getFileName(String path) {
    final slash = max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    if (slash == -1) return path;
    return path.substring(slash + 1);
  }
}

/// Truncates [text] in the middle so the beginning, end, and extension stay visible.
String middleEllipsis(String text, {int maxLength = 30}) {
  if (maxLength < 8) return text;
  final runes = text.runes.toList();
  if (runes.length <= maxLength) return text;
  final headLen = (maxLength - 1) ~/ 2;
  final tailLen = maxLength - 1 - headLen;
  return '${String.fromCharCodes(runes.sublist(0, headLen))}…${String.fromCharCodes(runes.sublist(runes.length - tailLen))}';
}
