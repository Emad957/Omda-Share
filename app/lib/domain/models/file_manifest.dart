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
    return FileManifest(
      sessionId: json['sessionId'] as String? ?? '',
      senderDevice: DeviceInfo.fromJson(json['senderDevice'] as Map<String, dynamic>? ?? {}),
      files: (json['files'] as List<dynamic>?)
              ?.map((e) => FileMetadata.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      pairingCode: json['pairingCode'] as String? ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
