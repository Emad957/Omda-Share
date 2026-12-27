class FileMetadata {
  final String id;
  final String name;
  final int size;
  final String relativePath;
  final String mimeType;
  final String sha256;
  final bool isFolder;
  final String? localAbsolutePath; // Only present on sender

  const FileMetadata({
    required this.id,
    required this.name,
    required this.size,
    this.relativePath = '',
    this.mimeType = 'application/octet-stream',
    this.sha256 = '',
    this.isFolder = false,
    this.localAbsolutePath,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'size': size,
      'relativePath': relativePath,
      'mimeType': mimeType,
      'sha256': sha256,
      'isFolder': isFolder,
    };
  }

  factory FileMetadata.fromJson(Map<String, dynamic> json) {
    final rawSize = (json['size'] as num?)?.toInt() ?? 0;
    return FileMetadata(
      id: json['id'] is String ? json['id'] as String : '',
      name: json['name'] is String ? json['name'] as String : 'file',
      size: rawSize < 0 ? 0 : rawSize,
      relativePath:
          json['relativePath'] is String ? json['relativePath'] as String : '',
      mimeType: json['mimeType'] is String
          ? json['mimeType'] as String
          : 'application/octet-stream',
      sha256: json['sha256'] is String ? json['sha256'] as String : '',
      isFolder: json['isFolder'] is bool ? json['isFolder'] as bool : false,
    );
  }

  FileMetadata copyWith({
    String? id,
    String? name,
    int? size,
    String? relativePath,
    String? mimeType,
    String? sha256,
    bool? isFolder,
    String? localAbsolutePath,
    bool clearLocalAbsolutePath = false,
  }) {
    final nextSize = size ?? this.size;
    return FileMetadata(
      id: id ?? this.id,
      name: name ?? this.name,
      size: nextSize < 0 ? 0 : nextSize,
      relativePath: relativePath ?? this.relativePath,
      mimeType: mimeType ?? this.mimeType,
      sha256: sha256 ?? this.sha256,
      isFolder: isFolder ?? this.isFolder,
      localAbsolutePath: clearLocalAbsolutePath
          ? null
          : (localAbsolutePath ?? this.localAbsolutePath),
    );
  }

  @override
  String toString() => 'FileMetadata(id: $id, name: $name, size: $size)';
}
