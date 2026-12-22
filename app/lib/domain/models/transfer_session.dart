import '../../core/app_strings.dart';
import 'device_info.dart';
import 'file_manifest.dart';

enum TransferStatus {
  idle,
  connecting,
  waitingApproval,
  transferring,
  paused,
  completed,
  failed,
  cancelled,
}

enum TransferStage {
  idle,
  connecting,
  handshake,
  keyExchange,
  waitingApproval,
  manifestNegotiation,
  dataChannels,
  firstChunk,
  streaming,
  verifying,
  completed,
  failed,
}

enum ConnectionType {
  lan('Wi-Fi (LAN)'),
  wifiDirect('Wi-Fi Direct'),
  localHotspot('Hotspot P2P'),
  web('Web Browser');

  final String label;
  const ConnectionType(this.label);
}

enum FileTransferStatus {
  pending,
  transferring,
  verifying,
  completed,
  failed,
  cancelled,
}

class TransferSession {
  final String sessionId;
  final DeviceInfo peerDevice;
  final bool isSender;
  FileManifest manifest;
  final ConnectionType connectionType;

  TransferStatus status;
  TransferStage stage;
  String? activeEndpoint; // e.g. 192.168.1.3:53318
  int transferredBytes;
  double currentSpeedBytesPerSec;
  int etaSeconds;
  int currentFileIndex;
  Map<String, int> fileBytesTransferred;
  Map<String, FileTransferStatus> fileStatuses;
  Map<String, String> fileLocalPaths;
  String? errorMessage;
  DateTime? startTime;
  DateTime? endTime;

  TransferSession({
    required this.sessionId,
    required this.peerDevice,
    required this.isSender,
    required this.manifest,
    this.connectionType = ConnectionType.lan,
    this.status = TransferStatus.idle,
    this.stage = TransferStage.idle,
    this.activeEndpoint,
    this.transferredBytes = 0,
    this.currentSpeedBytesPerSec = 0.0,
    this.etaSeconds = 0,
    this.currentFileIndex = 0,
    Map<String, int>? fileBytesTransferred,
    Map<String, FileTransferStatus>? fileStatuses,
    Map<String, String>? fileLocalPaths,
    this.errorMessage,
    this.startTime,
    this.endTime,
  })  : fileBytesTransferred = fileBytesTransferred ?? {},
        fileStatuses = fileStatuses ?? {},
        fileLocalPaths = fileLocalPaths ?? {} {
    for (final f in manifest.files) {
      if (fileStatuses == null) {
        this.fileStatuses[f.id] = FileTransferStatus.pending;
        this.fileBytesTransferred[f.id] = 0;
      }
      if (f.localAbsolutePath != null && f.localAbsolutePath!.isNotEmpty) {
        this.fileLocalPaths[f.id] = f.localAbsolutePath!;
      }
    }
  }

  String? getResolvedPath(String fileId) => fileLocalPaths[fileId];

  int get totalBytes => manifest.totalBytes;
  int get totalFiles => manifest.totalFiles;

  double get progress {
    if (totalBytes <= 0) return 0.0;
    return (transferredBytes / totalBytes).clamp(0.0, 1.0);
  }

  double fileProgress(String fileId) {
    final file = manifest.files.firstWhere(
      (f) => f.id == fileId,
      orElse: () => throw Exception('File not found'),
    );
    if (file.size <= 0) return 1.0;
    final transferred = fileBytesTransferred[fileId] ?? 0;
    return (transferred / file.size).clamp(0.0, 1.0);
  }

  String getStageDescription(AppStrings strings) {
    final ep = activeEndpoint != null ? ' ($activeEndpoint)' : '';
    switch (stage) {
      case TransferStage.idle:
        return strings.stageIdle;
      case TransferStage.connecting:
        return '${strings.stageConnecting}$ep';
      case TransferStage.handshake:
        return '${strings.stageHandshake}$ep';
      case TransferStage.keyExchange:
        return strings.stageKeyExchange;
      case TransferStage.waitingApproval:
        return strings.stageWaitingApproval;
      case TransferStage.manifestNegotiation:
        return strings.stageManifest;
      case TransferStage.dataChannels:
        return strings.stageDataChannels;
      case TransferStage.firstChunk:
        return strings.stageFirstChunk;
      case TransferStage.streaming:
        return strings.stageStreaming;
      case TransferStage.verifying:
        return strings.stageVerifying;
      case TransferStage.completed:
        return strings.completed;
      case TransferStage.failed:
        return strings.failed;
    }
  }

  void updateSpeedAndEta(double speedBytesPerSec) {
    currentSpeedBytesPerSec = speedBytesPerSec;
    final remainingBytes = totalBytes - transferredBytes;
    if (currentSpeedBytesPerSec > 0 && remainingBytes > 0) {
      etaSeconds = (remainingBytes / currentSpeedBytesPerSec).ceil();
    } else {
      etaSeconds = 0;
    }
  }
}
