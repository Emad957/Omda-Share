import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/logger.dart';
import '../domain/models/device_info.dart';

class HistoryFileEntry {
  final String name;
  final String path;
  final int size;
  final bool isSender;
  final DateTime timestamp;

  HistoryFileEntry({
    required this.name,
    required this.path,
    required this.size,
    required this.isSender,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'size': size,
        'isSender': isSender,
        'timestamp': timestamp.toIso8601String(),
      };

  factory HistoryFileEntry.fromJson(
    Map<String, dynamic> json, {
    bool fallbackIsSender = false,
    DateTime? fallbackTime,
  }) =>
      HistoryFileEntry(
        name: json['name'] as String? ?? 'file',
        path: json['path'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        isSender: json['isSender'] as bool? ?? fallbackIsSender,
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp'] as String) ??
                fallbackTime ??
                DateTime.now()
            : (fallbackTime ?? DateTime.now()),
      );
}

class HistoryItem {
  final String id;
  final String sessionId;
  final List<String> recordedSessionIds;
  final String pairSessionId;
  final String peerName;
  final String peerDeviceType;
  final bool isSender;
  final bool hasSentFiles;
  final bool hasReceivedFiles;
  final int fileCount;
  final int totalBytes;
  final DateTime timestamp;
  final List<String> fileNames;
  final List<String> filePaths;
  final List<HistoryFileEntry> files;
  final String status;

  HistoryItem({
    required this.id,
    required this.sessionId,
    List<String>? recordedSessionIds,
    this.pairSessionId = '',
    required this.peerName,
    this.peerDeviceType = 'unknown',
    required this.isSender,
    bool? hasSentFiles,
    bool? hasReceivedFiles,
    required this.fileCount,
    required this.totalBytes,
    required this.timestamp,
    required this.fileNames,
    required this.filePaths,
    List<HistoryFileEntry>? files,
    required this.status,
  })  : recordedSessionIds = recordedSessionIds ??
            [if (sessionId.isNotEmpty) sessionId],
        hasSentFiles = hasSentFiles ?? isSender,
        hasReceivedFiles = hasReceivedFiles ?? !isSender,
        files = files ??
            [
              for (var i = 0; i < fileNames.length; i++)
                HistoryFileEntry(
                  name: fileNames[i],
                  path: i < filePaths.length ? filePaths[i] : '',
                  size: 0,
                  isSender: isSender,
                  timestamp: timestamp,
                ),
            ];

  DeviceType get resolvedDeviceType {
    final parsed = DeviceType.fromString(peerDeviceType);
    if (parsed != DeviceType.unknown) return parsed;
    final lower = peerName.toLowerCase();
    if (lower.contains('desktop') ||
        lower.contains('windows') ||
        lower.contains('pc') ||
        lower.contains('laptop') ||
        lower.contains('mac')) {
      return DeviceType.desktop;
    }
    return DeviceType.phone;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sessionId': sessionId,
        'recordedSessionIds': recordedSessionIds,
        'pairSessionId': pairSessionId,
        'peerName': peerName,
        'peerDeviceType': peerDeviceType,
        'isSender': isSender,
        'hasSentFiles': hasSentFiles,
        'hasReceivedFiles': hasReceivedFiles,
        'fileCount': fileCount,
        'totalBytes': totalBytes,
        'timestamp': timestamp.toIso8601String(),
        'fileNames': fileNames,
        'filePaths': filePaths,
        'files': files.map((f) => f.toJson()).toList(),
        'status': status,
      };

  factory HistoryItem.fromJson(Map<String, dynamic> json) {
    final isSender = json['isSender'] as bool? ?? false;
    final timestamp = json['timestamp'] != null
        ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
        : DateTime.now();
    final names = (json['fileNames'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final paths = (json['filePaths'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final rawFiles = json['files'] as List<dynamic>?;
    final parsedFiles = rawFiles != null
        ? rawFiles
            .whereType<Map>()
            .map(
              (f) => HistoryFileEntry.fromJson(
                f is Map<String, dynamic> ? f : Map<String, dynamic>.from(f),
                fallbackIsSender: isSender,
                fallbackTime: timestamp,
              ),
            )
            .toList()
        : [
            for (var i = 0; i < names.length; i++)
              HistoryFileEntry(
                name: names[i],
                path: i < paths.length ? paths[i] : '',
                size: 0,
                isSender: isSender,
                timestamp: timestamp,
              ),
          ];

    final sent = json['hasSentFiles'] as bool? ??
        (parsedFiles.any((f) => f.isSender) || isSender);
    final received = json['hasReceivedFiles'] as bool? ??
        (parsedFiles.any((f) => !f.isSender) || !isSender);
    final parsedFileCount = (json['fileCount'] as num?)?.toInt() ?? names.length;
    final parsedTotalBytes = (json['totalBytes'] as num?)?.toInt() ?? 0;

    return HistoryItem(
      id: json['id'] as String? ?? '',
      sessionId: json['sessionId'] as String? ?? '',
      recordedSessionIds: (json['recordedSessionIds'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toList(),
      pairSessionId: json['pairSessionId'] as String? ?? '',
      peerName: json['peerName'] as String? ?? 'Device',
      peerDeviceType: json['peerDeviceType'] as String? ?? 'unknown',
      isSender: isSender,
      hasSentFiles: sent,
      hasReceivedFiles: received,
      fileCount: parsedFileCount < 0 ? 0 : parsedFileCount,
      totalBytes: parsedTotalBytes < 0 ? 0 : parsedTotalBytes,
      timestamp: timestamp,
      fileNames: names,
      filePaths: paths,
      files: parsedFiles,
      status: json['status'] as String? ?? 'completed',
    );
  }
}

class HistoryService {
  static const String _prefKeyHistory = 'omda_transfer_history';
  Future<void> _writeQueue = Future<void>.value();
  bool _corruptStorageLoaded = false;

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final next = _writeQueue.then((_) => action());
    _writeQueue = next.then((_) {}, onError: (_) {});
    return next;
  }

  List<String> _alignedPaths(HistoryItem item) {
    return List<String>.generate(
      item.fileNames.length,
      (i) => i < item.filePaths.length ? item.filePaths[i] : '',
    );
  }

  Future<List<HistoryItem>> _loadHistoryInternal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_prefKeyHistory);
      if (jsonStr == null || jsonStr.isEmpty) {
        _corruptStorageLoaded = false;
        return [];
      }

      final decoded = jsonDecode(jsonStr);
      if (decoded is! List) {
        throw const FormatException('Transfer history JSON root is not a list');
      }

      _corruptStorageLoaded = false;
      final items = <HistoryItem>[];
      for (var i = 0; i < decoded.length; i++) {
        final raw = decoded[i];
        try {
          if (raw is Map<String, dynamic>) {
            items.add(HistoryItem.fromJson(raw));
          } else if (raw is Map) {
            items.add(HistoryItem.fromJson(Map<String, dynamic>.from(raw)));
          } else {
            AppLogger.warning('Skipping non-map history entry at index $i');
          }
        } catch (e, st) {
          AppLogger.warning('Skipping corrupt history entry at index $i: $e');
          AppLogger.debug('Corrupt history entry stack: $st');
        }
      }
      return items;
    } catch (e, st) {
      _corruptStorageLoaded = true;
      AppLogger.error('Failed to load transfer history', e, st);
      return [];
    }
  }

  Future<List<HistoryItem>> getHistory() => _loadHistoryInternal();

  Future<void> addEntry(HistoryItem item) => _synchronized(() async {
        try {
          final history = await _loadHistoryInternal();
          if (_corruptStorageLoaded) {
            AppLogger.warning(
              'Refusing to overwrite history storage after corrupt JSON decode',
            );
            return;
          }

          // Deduplicate by sessionId so late progress/terminal emissions or
          // concurrent calls can never record the same transfer more than once.
          if (item.sessionId.isNotEmpty &&
              history.any(
                (e) =>
                    e.sessionId == item.sessionId ||
                    e.recordedSessionIds.contains(item.sessionId),
              )) {
            return;
          }

          // Merge transfers occurring inside the same paired room session under
          // one transaction card, ordered with the most recent activity on top.
          if (item.pairSessionId.isNotEmpty) {
            final existingIdx = history.indexWhere(
              (e) => e.pairSessionId == item.pairSessionId,
            );
            if (existingIdx != -1) {
              final existing = history.removeAt(existingIdx);
              final itemCompleted = item.status == 'completed';
              final existingCompleted = existing.status == 'completed';
              final combinedSessionIds = {
                ...existing.recordedSessionIds,
                if (existing.sessionId.isNotEmpty) existing.sessionId,
                ...item.recordedSessionIds,
                if (item.sessionId.isNotEmpty) item.sessionId,
              }.toList();

              final HistoryItem merged;
              if (existingCompleted && !itemCompleted) {
                // Do not let a failed/cancelled follow-up inflate completed totals or status.
                merged = HistoryItem(
                  id: existing.id,
                  sessionId: existing.sessionId,
                  recordedSessionIds: combinedSessionIds,
                  pairSessionId: existing.pairSessionId,
                  peerName: item.peerName,
                  peerDeviceType: item.peerDeviceType != 'unknown'
                      ? item.peerDeviceType
                      : existing.peerDeviceType,
                  isSender: existing.isSender,
                  hasSentFiles: existing.hasSentFiles,
                  hasReceivedFiles: existing.hasReceivedFiles,
                  fileCount: existing.fileCount,
                  totalBytes: existing.totalBytes,
                  timestamp: existing.timestamp,
                  fileNames: existing.fileNames,
                  filePaths: _alignedPaths(existing),
                  files: existing.files,
                  status: 'completed',
                );
              } else if (!existingCompleted && itemCompleted) {
                // Promote to completed using only the completed transfer's files and totals.
                merged = HistoryItem(
                  id: existing.id,
                  sessionId: item.sessionId,
                  recordedSessionIds: combinedSessionIds,
                  pairSessionId: existing.pairSessionId,
                  peerName: item.peerName,
                  peerDeviceType: item.peerDeviceType != 'unknown'
                      ? item.peerDeviceType
                      : existing.peerDeviceType,
                  isSender: item.isSender,
                  hasSentFiles: item.hasSentFiles,
                  hasReceivedFiles: item.hasReceivedFiles,
                  fileCount: item.fileCount,
                  totalBytes: item.totalBytes,
                  timestamp: item.timestamp,
                  fileNames: item.fileNames,
                  filePaths: _alignedPaths(item),
                  files: item.files,
                  status: 'completed',
                );
              } else {
                final combinedFiles = [...item.files, ...existing.files];
                final combinedNames = [...item.fileNames, ...existing.fileNames];
                final combinedPaths = [
                  ..._alignedPaths(item),
                  ..._alignedPaths(existing),
                ];
                merged = HistoryItem(
                  id: existing.id,
                  sessionId: item.sessionId,
                  recordedSessionIds: combinedSessionIds,
                  pairSessionId: existing.pairSessionId,
                  peerName: item.peerName,
                  peerDeviceType: item.peerDeviceType != 'unknown'
                      ? item.peerDeviceType
                      : existing.peerDeviceType,
                  isSender: item.isSender,
                  hasSentFiles: existing.hasSentFiles || item.hasSentFiles,
                  hasReceivedFiles:
                      existing.hasReceivedFiles || item.hasReceivedFiles,
                  fileCount: existing.fileCount + item.fileCount,
                  totalBytes: existing.totalBytes + item.totalBytes,
                  timestamp: item.timestamp,
                  fileNames: combinedNames,
                  filePaths: combinedPaths,
                  files: combinedFiles,
                  status: itemCompleted ? 'completed' : item.status,
                );
              }
              history.insert(0, merged);
              final prefs = await SharedPreferences.getInstance();
              final jsonStr =
                  jsonEncode(history.map((e) => e.toJson()).toList());
              await prefs.setString(_prefKeyHistory, jsonStr);
              return;
            }
          }

          history.insert(0, item);
          // Keep up to 200 sessions
          if (history.length > 200) {
            history.removeRange(200, history.length);
          }

          final prefs = await SharedPreferences.getInstance();
          final jsonStr = jsonEncode(history.map((e) => e.toJson()).toList());
          await prefs.setString(_prefKeyHistory, jsonStr);
        } catch (e, st) {
          AppLogger.error('Failed to save history entry', e, st);
        }
      });

  Future<void> deleteEntry(String id) => _synchronized(() async {
        try {
          final history = await _loadHistoryInternal();
          if (_corruptStorageLoaded) {
            AppLogger.warning(
              'Refusing to overwrite history storage after corrupt JSON decode',
            );
            return;
          }
          history.removeWhere((e) => e.id == id);
          final prefs = await SharedPreferences.getInstance();
          final jsonStr = jsonEncode(history.map((e) => e.toJson()).toList());
          await prefs.setString(_prefKeyHistory, jsonStr);
        } catch (e, st) {
          AppLogger.error('Failed to delete history entry', e, st);
        }
      });

  Future<void> clearAll() => _synchronized(() async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_prefKeyHistory);
        _corruptStorageLoaded = false;
      });
}
