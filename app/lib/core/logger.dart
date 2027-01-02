import 'dart:async';
import 'dart:collection';
import 'dart:developer' as dev;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum LogLevel { debug, info, warning, error }

class LogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final String tag;
  final String message;
  final String? error;
  final String? stackTrace;

  LogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.error,
    this.stackTrace,
  });

  String format() {
    final timeStr = timestamp.toIso8601String().substring(11, 23);
    final lvl = level.name.toUpperCase().padRight(5);
    var res = '[$timeStr][$lvl][$tag] $message';
    if (error != null) res += ' | ERROR: $error';
    if (stackTrace != null) res += '\n$stackTrace';
    return res;
  }
}

class AppLogger {
  static bool enableLogging = true;
  static File? _logFile;
  static IOSink? _fileSink;
  static bool _initialized = false;
  static final ListQueue<LogEntry> _recentLogs = ListQueue<LogEntry>(2000);
  static final StreamController<LogEntry> _logStreamController =
      StreamController<LogEntry>.broadcast();

  static Stream<LogEntry> get logStream => _logStreamController.stream;

  /// Initializes file logging on Windows and Android.
  /// Starts a fresh log file on every cold launch so previous sessions do not accumulate.
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _recentLogs.clear();

    try {
      String? logDirPath;

      if (Platform.isWindows) {
        // First try next to the executable
        try {
          final exeDir = File(Platform.resolvedExecutable).parent.path;
          final testFile = File('$exeDir/omdashare.log');
          await testFile.writeAsString('', mode: FileMode.write);
          logDirPath = exeDir;
        } catch (_) {
          // Fallback to LocalAppData
          final localAppData = Platform.environment['LOCALAPPDATA'];
          if (localAppData != null) {
            final dir = Directory('$localAppData/OmdaShare');
            if (!await dir.exists()) await dir.create(recursive: true);
            logDirPath = dir.path;
          }
        }
      } else if (Platform.isAndroid || Platform.isIOS) {
        try {
          final docDir = await getApplicationDocumentsDirectory();
          logDirPath = docDir.path;
        } catch (e) {
          // If path_provider fails during early init, wait or fallback
          logDirPath = Directory.systemTemp.path;
        }
      }

      if (logDirPath != null) {
        _logFile = File('$logDirPath/omdashare.log');
        final sink = _logFile!.openWrite(mode: FileMode.write);
        sink.done.catchError((Object e) {
          if (identical(_fileSink, sink)) {
            _fileSink = null;
          }
          debugPrint('[OmdaShare][WARN] Log file sink error: $e');
        });
        _fileSink = sink;
        info('Logger initialized. Log file: ${_logFile!.path}', 'OmdaShare');
      }
    } catch (e) {
      debugPrint('[OmdaShare][WARN] Failed to open log file: $e');
    }
  }

  static String? get logFilePath => _logFile?.path;

  static List<LogEntry> getRecentLogs([int count = 500]) {
    final list = _recentLogs.toList();
    if (list.length <= count) return list;
    return list.sublist(list.length - count);
  }

  static String _sanitizeLogText(String raw) {
    return raw.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
  }

  static Future<String> getAllLogsAsString() async {
    try {
      await _fileSink?.flush();
    } catch (_) {}
    if (_logFile != null && await _logFile!.exists()) {
      try {
        final raw = await _logFile!.readAsString();
        // If the log file contains NUL bytes (e.g. concurrent sink offset),
        // prefer the clean chronological in-memory ring buffer.
        if (!raw.contains('\x00') && raw.isNotEmpty) {
          return _sanitizeLogText(raw);
        }
      } catch (e) {
        // Fallback to memory
      }
    }
    return _sanitizeLogText(_recentLogs.map((e) => e.format()).join('\n'));
  }

  static void _log(
    LogLevel level,
    String message, {
    String tag = 'OmdaShare',
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!enableLogging) return;

    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      tag: tag,
      message: message,
      error: error?.toString(),
      stackTrace: stackTrace?.toString(),
    );

    // Keep ring buffer
    if (_recentLogs.length >= 2000) {
      _recentLogs.removeFirst();
    }
    _recentLogs.add(entry);

    if (!_logStreamController.isClosed) {
      _logStreamController.add(entry);
    }

    final formatted = entry.format();

    // Console output for logcat and stdout (debug builds only)
    if (kDebugMode) {
      // ignore: avoid_print
      print(formatted);
      dev.log(formatted, name: tag, error: error, stackTrace: stackTrace);
    }

    // Write to disk
    try {
      _fileSink?.writeln(formatted);
    } catch (_) {}
  }

  static void debug(String message, [String tag = 'OmdaShare']) {
    _log(LogLevel.debug, message, tag: tag);
  }

  static void info(String message, [String tag = 'OmdaShare']) {
    _log(LogLevel.info, message, tag: tag);
  }

  static void warning(String message, [String tag = 'OmdaShare']) {
    _log(LogLevel.warning, message, tag: tag);
  }

  static void error(
    String message, [
    Object? error,
    StackTrace? stackTrace,
    String tag = 'OmdaShare',
  ]) {
    _log(LogLevel.error, message, tag: tag, error: error, stackTrace: stackTrace);
  }

  static Future<void> close() async {
    final sink = _fileSink;
    _fileSink = null;
    if (sink == null) return;
    try {
      await sink.flush();
    } catch (_) {}
    try {
      await sink.close();
    } catch (_) {}
  }

  /// Clears in-memory and on-disk logs when the app is permanently closed.
  static Future<void> clearOnExit() async {
    _recentLogs.clear();
    await close();
    try {
      if (_logFile != null && await _logFile!.exists()) {
        await _logFile!.writeAsString('', mode: FileMode.write);
      }
    } catch (_) {}
    _initialized = false;
  }
}
