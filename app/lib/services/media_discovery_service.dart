import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import '../core/app_strings.dart';
import '../domain/models/file_metadata.dart';

class DiscoveredMediaItem {
  final String id;
  final String name;
  final String path;
  final int size;
  final DateTime dateModified;
  final String folder;
  final int durationMs;
  final String? artist;
  final String? album;
  final String type; // 'photo', 'video', 'audio', 'document'

  DiscoveredMediaItem({
    required this.id,
    required this.name,
    required this.path,
    required this.size,
    required this.dateModified,
    required this.folder,
    this.durationMs = 0,
    this.artist,
    this.album,
    required this.type,
  });

  FileMetadata toFileMetadata() {
    return FileMetadata(
      id: 'media_${id}_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      size: size,
      localAbsolutePath: path,
    );
  }

  String get formattedDuration {
    if (durationMs <= 0) return '';
    final totalSeconds = (durationMs / 1000).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    final hours = minutes ~/ 60;
    if (hours > 0) {
      final remMinutes = minutes % 60;
      return '$hours:${remMinutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedSize {
    if (size <= 0) return '0 B';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class DiscoveredAppItem {
  final String name;
  final String packageName;
  final String apkPath;
  final int size;
  final String version;
  final bool isSystem;
  final String category; // 'user' or 'others'
  final bool isNew;
  final int lastUpdateTime;

  DiscoveredAppItem({
    required this.name,
    required this.packageName,
    required this.apkPath,
    required this.size,
    required this.version,
    required this.isSystem,
    this.category = 'user',
    this.isNew = false,
    required this.lastUpdateTime,
  });

  FileMetadata toFileMetadata() {
    // Sanitize app name for APK file output
    final safeName = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return FileMetadata(
      id: 'app_${packageName}_${DateTime.now().millisecondsSinceEpoch}',
      name: '$safeName.apk',
      size: size,
      localAbsolutePath: apkPath,
    );
  }

  String get formattedSize {
    if (size <= 0) return '0 B';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class DiscoveredContactItem {
  final String id;
  final String name;
  final List<String> phones;

  DiscoveredContactItem({
    required this.id,
    required this.name,
    required this.phones,
  });

  String get primaryPhone => phones.isNotEmpty ? phones.first : '';

  static String _escapeVcardValue(String value) {
    return value
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .replaceAll('\\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
  }

  static String _sanitizeVcardPhone(String value) {
    return value.replaceAll('\r', '').replaceAll('\n', '').trim();
  }

  ({String base, String safeId, List<int> bytes}) _buildVcfPayload() {
    final safeName = name
        .replaceAll(RegExp(r'[\r\n\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .trim();
    final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final base = safeName.isNotEmpty ? safeName : 'contact_$safeId';
    final escapedName = _escapeVcardValue(name);
    final buf = StringBuffer()
      ..write('BEGIN:VCARD\r\n')
      ..write('VERSION:3.0\r\n')
      ..write('FN:$escapedName\r\n')
      ..write('N:;$escapedName;;;\r\n');
    for (final phone in phones) {
      final cleanPhone = _sanitizeVcardPhone(phone);
      if (cleanPhone.isEmpty) continue;
      buf.write('TEL;TYPE=CELL:$cleanPhone\r\n');
    }
    buf.write('END:VCARD\r\n');
    return (base: base, safeId: safeId, bytes: utf8.encode(buf.toString()));
  }

  /// Writes a temporary `.vcf` vCard file on disk and returns its [FileMetadata].
  FileMetadata toVcfFileMetadata() {
    final payload = _buildVcfPayload();
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}omdashare_vcards');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    // Include safeId on disk so duplicate contact names keep distinct paths,
    // while keeping the transferred filename clean (`$base.vcf`).
    final file = File('${dir.path}${Platform.pathSeparator}${payload.base}_${payload.safeId}.vcf');
    file.writeAsBytesSync(payload.bytes);

    return FileMetadata(
      id: 'contact_${id}_${file.path.hashCode}',
      name: '${payload.base}.vcf',
      size: payload.bytes.length,
      mimeType: 'text/vcard',
      localAbsolutePath: file.path,
    );
  }

  /// Async variant of [toVcfFileMetadata] that avoids blocking the UI thread.
  Future<FileMetadata> toVcfFileMetadataAsync() async {
    final payload = _buildVcfPayload();
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}omdashare_vcards');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}${Platform.pathSeparator}${payload.base}_${payload.safeId}.vcf');
    await file.writeAsBytes(payload.bytes);

    return FileMetadata(
      id: 'contact_${id}_${file.path.hashCode}',
      name: '${payload.base}.vcf',
      size: payload.bytes.length,
      mimeType: 'text/vcard',
      localAbsolutePath: file.path,
    );
  }
}

class DiscoveredFolderEntry {
  final String name;
  final String path;
  final bool isDirectory;
  final int size;
  final int itemCount;
  final DateTime dateModified;

  DiscoveredFolderEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    required this.size,
    required this.itemCount,
    required this.dateModified,
  });

  String get formattedSize {
    if (isDirectory) return '$itemCount عنصر';
    if (size <= 0) return '0 B';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class MediaDiscoveryService {
  static final Map<String, Uint8List> _appIconCache = {};
  static final Map<String, Uint8List> _videoThumbCache = {};

  static Uint8List? _lruGet(Map<String, Uint8List> cache, String key) {
    final value = cache.remove(key);
    if (value != null) {
      cache[key] = value;
    }
    return value;
  }

  static Future<List<DiscoveredMediaItem>> fetchMediaItems(String type) async {
    return _fetchDesktopMediaItems(type);
  }

  static Future<List<DiscoveredAppItem>> fetchInstalledApps() async {
    return [];
  }

  static Future<Uint8List?> fetchAppIcon(String packageName) async {
    return _lruGet(_appIconCache, packageName);
  }

  static Future<Uint8List?> fetchVideoThumbnail(String path) async {
    return _lruGet(_videoThumbCache, path);
  }

  static Future<List<DiscoveredContactItem>> fetchContacts() async {
    return [];
  }

  static Future<List<DiscoveredFolderEntry>> fetchFolderContents([String? path]) async {
    return _fetchDesktopFolderContents(path);
  }

  static String? get _desktopHome =>
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];

  static Future<List<DiscoveredMediaItem>> _fetchDesktopMediaItems(String type) async {
    final home = _desktopHome;
    if (home == null || home.isEmpty) return [];

    final Set<String> exts;
    final List<String> roots;
    switch (type) {
      case 'photos':
        exts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};
        roots = [p.join(home, 'Pictures'), p.join(home, 'Downloads'), p.join(home, 'Desktop')];
        break;
      case 'videos':
        exts = {'.mp4', '.mkv', '.avi', '.mov', '.webm', '.wmv'};
        roots = [p.join(home, 'Videos'), p.join(home, 'Downloads')];
        break;
      case 'music':
        exts = {'.mp3', '.wav', '.flac', '.m4a', '.ogg', '.aac'};
        roots = [p.join(home, 'Music'), p.join(home, 'Downloads')];
        break;
      default:
        exts = {
          '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
          '.txt', '.zip', '.rar', '.7z', '.apk', '.exe', '.msi'
        };
        roots = [p.join(home, 'Documents'), p.join(home, 'Downloads'), p.join(home, 'Desktop')];
    }

    final items = <DiscoveredMediaItem>[];
    final seen = <String>{};

    for (final root in roots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      try {
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is! File) continue;
          final ext = p.extension(entity.path).toLowerCase();
          if (!exts.contains(ext) || !seen.add(entity.path)) continue;
          try {
            final stat = entity.statSync();
            items.add(
              DiscoveredMediaItem(
                id: 'desktop_${entity.path.hashCode}',
                name: p.basename(entity.path),
                path: entity.path,
                size: stat.size,
                dateModified: stat.modified,
                folder: p.basename(root),
                type: type,
              ),
            );
          } catch (_) {}
        }
      } catch (_) {}
    }

    items.sort((a, b) => b.dateModified.compareTo(a.dateModified));
    return items;
  }

  static Future<List<DiscoveredFolderEntry>> _fetchDesktopFolderContents(String? path) async {
    if (path == null || path.isEmpty) {
      final home = _desktopHome;
      if (home == null || home.isEmpty) return [];
      final candidates = ['Desktop', 'Downloads', 'Documents', 'Pictures', 'Videos', 'Music'];
      final entries = <DiscoveredFolderEntry>[];
      for (final name in candidates) {
        final full = p.join(home, name);
        final dir = Directory(full);
        if (dir.existsSync()) {
          int count = 0;
          try {
            count = dir.listSync(followLinks: false).length;
          } catch (_) {}
          DateTime modified = DateTime.fromMillisecondsSinceEpoch(0);
          try {
            modified = dir.statSync().modified;
          } catch (_) {}
          entries.add(
            DiscoveredFolderEntry(
              name: name,
              path: full,
              isDirectory: true,
              size: 0,
              itemCount: count,
              dateModified: modified,
            ),
          );
        }
      }
      return entries;
    }

    final dir = Directory(path);
    if (!dir.existsSync()) return [];

    final dirs = <DiscoveredFolderEntry>[];
    final files = <DiscoveredFolderEntry>[];

    try {
      for (final entity in dir.listSync(followLinks: false)) {
        try {
          final name = p.basename(entity.path);
          if (name.startsWith('.')) continue;
          final stat = entity.statSync();
          if (entity is Directory) {
            dirs.add(
              DiscoveredFolderEntry(
                name: name,
                path: entity.path,
                isDirectory: true,
                size: 0,
                itemCount: 0,
                dateModified: stat.modified,
              ),
            );
          } else if (entity is File) {
            files.add(
              DiscoveredFolderEntry(
                name: name,
                path: entity.path,
                isDirectory: false,
                size: stat.size,
                itemCount: 0,
                dateModified: stat.modified,
              ),
            );
          }
        } catch (_) {}
      }
    } catch (_) {}

    dirs.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    files.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [...dirs, ...files];
  }

  /// Groups media items day-by-day for recent items (Today, Yesterday, and
  /// individual calendar days within the last 14 days) and by month/year for older items.
  static Map<String, List<DiscoveredMediaItem>> groupByDate(
    List<DiscoveredMediaItem> items, {
    required AppStrings strings,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final fourteenDaysAgo = today.subtract(const Duration(days: 14));

    final Map<String, List<DiscoveredMediaItem>> groups = {};

    for (final item in items) {
      final itemDate = DateTime(
        item.dateModified.year,
        item.dateModified.month,
        item.dateModified.day,
      );

      String groupKey;
      if (itemDate.isAtSameMomentAs(today) || itemDate.isAfter(today)) {
        groupKey = strings.today;
      } else if (itemDate.isAtSameMomentAs(yesterday)) {
        groupKey = strings.yesterday;
      } else if (itemDate.isAfter(fourteenDaysAgo)) {
        try {
          groupKey = DateFormat('EEEE, d MMM', strings.langCode)
              .format(item.dateModified);
        } catch (_) {
          groupKey = DateFormat('EEEE, d MMM').format(item.dateModified);
        }
      } else {
        try {
          groupKey = DateFormat('MMMM yyyy', strings.langCode)
              .format(item.dateModified);
        } catch (_) {
          groupKey = DateFormat('MMMM yyyy').format(item.dateModified);
        }
      }

      groups.putIfAbsent(groupKey, () => []).add(item);
    }

    return groups;
  }
}
