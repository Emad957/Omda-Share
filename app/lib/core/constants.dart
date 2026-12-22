// Core constants for OmdaShare

class AppConstants {
  static const String appName = 'OmdaShare';
  static const String appVersion = '1.0.0';
  static const int protocolVersion = 1;

  // Network Ports
  static const int defaultDiscoveryPort = 53317; // UDP broadcast / multicast
  static const int defaultTransferPort = 53318;  // TCP control & data channel
  static const int defaultWebSharePort = 53319;  // HTTP web fallback server

  // Magic bytes / Identification
  static const String broadcastMagic = 'OMDASHARE_BEACON_V1';
  static const String reverseConnectMagic = 'OMDASHARE_REVERSE_V1';

  // Chunking and Streaming Defaults
  static const int minChunkSize = 256 * 1024;    // 256 KB
  static const int defaultChunkSize = 1024 * 1024;// 1 MB (High-throughput streaming)
  static const int maxChunkSize = 2 * 1024 * 1024;// 2 MB
  static const int defaultParallelStreams = 4;   // 4 concurrent parallel streams

  // Timeouts & Intervals
  static const Duration discoveryBeaconInterval = Duration(milliseconds: 1500);
  static const Duration peerTimeout = Duration(seconds: 6);
  static const Duration connectionTimeout = Duration(seconds: 10);
  static const Duration handshakeTimeout = Duration(seconds: 8);

  // Buffer tuning
  static const int socketSendBufferSize = 1024 * 1024; // 1 MB
  static const int socketReceiveBufferSize = 1024 * 1024; // 1 MB

  // Already compressed file extensions (bypass any compression attempt)
  static const Set<String> preCompressedExtensions = {
    'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz', 'zst',
    'apk', 'aab', 'ipa',
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'avif',
    'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp',
    'mp3', 'aac', 'ogg', 'm4a', 'flac', 'opus', 'wav',
    'pdf', 'docx', 'xlsx', 'pptx'
  };

  static bool isPreCompressed(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex == -1) return false;
    final ext = fileName.substring(dotIndex + 1).toLowerCase();
    return preCompressedExtensions.contains(ext);
  }
}
