import 'device_info.dart';
import 'file_metadata.dart';

class FileManifest {
  final String sessionId;
  final DeviceInfo senderDevice;
  final List<FileMetadata> files;
  final String pairingCode;
  final DateTime createdAt;

  FileManifest({
    required this.sessionId,
    required this.senderDevice,
    required this.files,
    required this.pairingCode,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  int get totalBytes => files.fold(0, (sum, f) => sum + f.size);
  int get totalFiles => files.length;

  Map<String, dynamic> toJson() {
    return {
      'sessionId': sessionId,
      'senderDevice': senderDevice.toJson(),
      'files': files.map((f) => f.toJson()).toList(),
      'pairingCode': pairingCode,
      'createdAt': createdAt.toIso8601String(),
      'totalBytes': totalBytes,
      'totalFiles': totalFiles,
    };
  }

  factory FileManifest.fromJson(Map<String, dynamic> json) {
    final rawSender = json['senderDevice'];
    final senderMap = rawSender is Map<String, dynamic>
        ? rawSender
        : (rawSender is Map ? Map<String, dynamic>.from(rawSender) : <String, dynamic>{});
    final rawFiles = json['files'];
    final parsedFiles = rawFiles is List
        ? rawFiles
            .whereType<Map>()
            .map(
              (e) => FileMetadata.fromJson(
                e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e),
              ),
            )
            .toList()
        : <FileMetadata>[];

    return FileManifest(
      sessionId: json['sessionId'] is String ? json['sessionId'] as String : '',
      senderDevice: DeviceInfo.fromJson(senderMap),
      files: parsedFiles,
      pairingCode: json['pairingCode'] is String ? json['pairingCode'] as String : '',
      createdAt: json['createdAt'] is String
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
