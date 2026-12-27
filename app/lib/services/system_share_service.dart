import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/logger.dart';
import '../domain/models/file_metadata.dart';

class SharedPayload {
  final List<FileMetadata> files;
  final List<String> rawPaths;
  final String? text;

  const SharedPayload({
    this.files = const [],
    this.rawPaths = const [],
    this.text,
  });

  bool get isEmpty => files.isEmpty && rawPaths.isEmpty && (text == null || text!.trim().isEmpty);
}

/// Bridges Android Share Sheet (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`),
/// Windows CLI launch arguments / "Send To" Explorer shortcut, and native disk
/// free-space queries.
class SystemShareService {
  static const MethodChannel _channel = MethodChannel('com.omdashare.app/p2p');

  static void Function(SharedPayload payload)? _onShareListener;
  static final List<SharedPayload> _pendingPayloads = [];
  static bool _handlerRegistered = false;

  static void _ensureAndroidHandlerRegistered() {
    if (_handlerRegistered || kIsWeb || !Platform.isAndroid) return;
    _handlerRegistered = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedPayload') {
        final payload = _parseAndroidPayload(call.arguments);
        if (payload != null && !payload.isEmpty) {
          _dispatchOrBufferPayload(payload);
        }
      }
    });
  }

  static void _dispatchOrBufferPayload(SharedPayload payload) {
    if (payload.isEmpty) return;
    final listener = _onShareListener;
    if (listener != null) {
      listener(payload);
    } else {
      _pendingPayloads.add(payload);
    }
  }

  static void listenForIncomingShares(void Function(SharedPayload payload) onShare) {
    _onShareListener = onShare;
    _ensureAndroidHandlerRegistered();
    if (_pendingPayloads.isNotEmpty) {
      final buffered = List<SharedPayload>.from(_pendingPayloads);
      _pendingPayloads.clear();
      for (final payload in buffered) {
        onShare(payload);
      }
    }
  }

  static Future<SharedPayload?> consumeInitialPayload(List<String> cliArgs) async {
    if (kIsWeb) return null;

    if (Platform.isAndroid) {
      _ensureAndroidHandlerRegistered();
      try {
        final raw = await _channel.invokeMethod<dynamic>('getInitialSharedPayload');
        return _parseAndroidPayload(raw);
      } catch (e) {
        AppLogger.warning('Failed to query initial shared payload: $e');
        return null;
      }
    }

    if (Platform.isWindows && cliArgs.isNotEmpty) {
      final validPaths = _extractValidCliPaths(cliArgs);
      if (validPaths.isNotEmpty) {
        return SharedPayload(rawPaths: validPaths);
      }
    }

    return null;
  }

  static SharedPayload? _parseAndroidPayload(dynamic raw) {
    if (raw is! Map) return null;
    final rawFiles = raw['files'];
    final sharedText = raw['text'] as String?;
    final files = <FileMetadata>[];

    if (rawFiles is List) {
      for (var i = 0; i < rawFiles.length; i++) {
        final item = rawFiles[i];
        if (item is! Map) continue;
        final path = item['path'] as String?;
        final name = item['name'] as String?;
        final size = (item['size'] as num?)?.toInt() ?? 0;
        if (path == null || path.isEmpty) continue;
        files.add(FileMetadata(
          id: 'sys_share_${i}_${DateTime.now().millisecondsSinceEpoch}',
          name: name ?? p.basename(path),
          size: size,
          localAbsolutePath: path,
        ));
      }
    }

    final payload = SharedPayload(
      files: files,
      text: (sharedText != null && sharedText.trim().isNotEmpty) ? sharedText.trim() : null,
    );
    return payload.isEmpty ? null : payload;
  }

  // ── Windows Single-Instance Share IPC ────────────────────────────────────

  static const int _windowsIpcPort = 53320;
  static const int _windowsIpcMaxBytes = 256 * 1024;
  static const Duration _windowsIpcReadTimeout = Duration(seconds: 3);
  static const String _windowsIpcProtocol = 'omdashare_ipc_v1';
  static const String _windowsIpcAck = 'OMDASHARE_IPC_OK';
  static ServerSocket? _windowsIpcServer;

  static List<String> _extractValidCliPaths(List<String> cliArgs) {
    final validPaths = <String>[];
    for (final arg in cliArgs) {
      final cleaned = arg.trim();
      if (cleaned.isEmpty || cleaned.startsWith('-')) continue;
      try {
        if (FileSystemEntity.typeSync(cleaned) != FileSystemEntityType.notFound) {
          validPaths.add(p.absolute(cleaned));
        }
      } catch (e) {
        AppLogger.warning('Skipping invalid CLI path "$cleaned": $e');
      }
    }
    return validPaths;
  }

  static Future<String?> _readIpcLine(
    Socket socket, {
    required int maxBytes,
    required Duration timeout,
  }) async {
    final buffer = <int>[];
    final completer = Completer<String?>();
    late final StreamSubscription<Uint8List> sub;
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    });

    sub = socket.listen(
      (chunk) {
        if (completer.isCompleted) return;
        for (final b in chunk) {
          if (b == 10) {
            completer.complete(utf8.decode(buffer, allowMalformed: true).trim());
            return;
          }
          if (buffer.length >= maxBytes) {
            completer.complete(null);
            return;
          }
          buffer.add(b);
        }
      },
      onError: (_) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(
            buffer.isEmpty ? null : utf8.decode(buffer, allowMalformed: true).trim(),
          );
        }
      },
      cancelOnError: true,
    );

    try {
      return await completer.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  /// If OmdaShare is already running on Windows and this process was launched
  /// via Explorer's right-click menu with file/folder args, forwards them to
  /// the running instance and returns `true` only after receiving a valid ACK
  /// so this duplicate process can exit safely.
  static Future<bool> tryForwardCliArgsToRunningInstance(List<String> cliArgs) async {
    if (kIsWeb || !Platform.isWindows || cliArgs.isEmpty) return false;
    final validPaths = _extractValidCliPaths(cliArgs);
    if (validPaths.isEmpty) return false;

    Socket? socket;
    try {
      socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _windowsIpcPort,
        timeout: const Duration(milliseconds: 450),
      );
      final payloadBytes = utf8.encode(
        '${jsonEncode({'protocol': _windowsIpcProtocol, 'paths': validPaths})}\n',
      );
      if (payloadBytes.length > _windowsIpcMaxBytes) {
        AppLogger.warning('CLI share payload exceeds IPC limit (${payloadBytes.length} bytes)');
        return false;
      }
      socket.add(payloadBytes);
      await socket.flush();
      final ack = await _readIpcLine(
        socket,
        maxBytes: 128,
        timeout: const Duration(milliseconds: 1200),
      );
      return ack == _windowsIpcAck;
    } catch (_) {
      return false;
    } finally {
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  /// Listens on loopback for file/folder paths forwarded by Windows right-click launches.
  static Future<void> startWindowsSingleInstanceServer() async {
    if (kIsWeb || !Platform.isWindows || _windowsIpcServer != null) return;
    try {
      _windowsIpcServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _windowsIpcPort,
      );
      _windowsIpcServer!.listen((socket) async {
        try {
          final raw = await _readIpcLine(
            socket,
            maxBytes: _windowsIpcMaxBytes,
            timeout: _windowsIpcReadTimeout,
          );
          if (raw == null || raw.isEmpty) return;
          final decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic> ||
              decoded['protocol'] != _windowsIpcProtocol) {
            return;
          }
          final paths = (decoded['paths'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              [];
          socket.add(utf8.encode('$_windowsIpcAck\n'));
          await socket.flush();
          if (paths.isNotEmpty) {
            _dispatchOrBufferPayload(SharedPayload(rawPaths: paths));
          }
        } catch (e) {
          AppLogger.warning('Windows IPC read error: $e');
        } finally {
          try {
            await socket.close();
          } catch (_) {}
        }
      });
    } catch (e) {
      AppLogger.info('Windows single-instance IPC not bound: $e');
    }
  }

  /// Stops the loopback single-instance IPC server if running.
  static Future<void> stopWindowsSingleInstanceServer() async {
    final server = _windowsIpcServer;
    _windowsIpcServer = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {}
    }
  }

  // ── Windows Explorer Right-Click Context Menu ("Share with OmdaShare") ───

  static const String _ctxFileKey = r'HKCU\Software\Classes\*\shell\OmdaShare';
  static const String _ctxDirKey = r'HKCU\Software\Classes\Directory\shell\OmdaShare';
  static const String _ctxInitPrefKey = 'windows_context_menu_initialized';

  static bool isWindowsContextMenuRegistered() {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final res = Process.runSync('reg', ['query', _ctxFileKey]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isWindowsContextMenuRegisteredAsync() async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final res = await Process.run('reg', ['query', _ctxFileKey]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> registerWindowsContextMenu() async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final exe = Platform.resolvedExecutable;
      final commandVal = '"$exe" "%1"';
      final iconVal = '$exe,0';

      for (final key in [_ctxFileKey, _ctxDirKey]) {
        final r1 = await Process.run('reg', ['add', key, '/ve', '/d', 'Share with OmdaShare', '/f']);
        final r2 = await Process.run('reg', ['add', key, '/v', 'Icon', '/d', iconVal, '/f']);
        final r3 = await Process.run('reg', ['add', '$key\\command', '/ve', '/d', commandVal, '/f']);
        if (r1.exitCode != 0 || r2.exitCode != 0 || r3.exitCode != 0) {
          return false;
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('Failed to register Windows right-click context menu', e, st);
      return false;
    }
  }

  static Future<bool> unregisterWindowsContextMenu() async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      for (final key in [_ctxFileKey, _ctxDirKey]) {
        await Process.run('reg', ['delete', key, '/f']);
      }
      return !await isWindowsContextMenuRegisteredAsync();
    } catch (e) {
      AppLogger.warning('Failed to unregister Windows context menu: $e');
      return false;
    }
  }

  /// Registers the right-click "Share with OmdaShare" menu automatically once
  /// on Windows first launch (while respecting if the user disables it later).
  static Future<void> ensureWindowsContextMenuDefault() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final initialized = prefs.getBool(_ctxInitPrefKey) ?? false;
      if (!initialized) {
        await registerWindowsContextMenu();
        await prefs.setBool(_ctxInitPrefKey, true);
      } else if (await isWindowsContextMenuRegisteredAsync()) {
        // Keep the executable path refreshed in case the Release folder moved.
        await registerWindowsContextMenu();
      }
    } catch (e) {
      AppLogger.warning('ensureWindowsContextMenuDefault failed: $e');
    }
  }

  // ── Windows "Send To" Explorer Integration ──────────────────────────────

  static String? get _windowsSendToShortcutPath {
    if (!Platform.isWindows) return null;
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return null;
    return p.join(appData, 'Microsoft', 'Windows', 'SendTo', 'OmdaShare.lnk');
  }

  static bool isWindowsSendToRegistered() {
    final shortcut = _windowsSendToShortcutPath;
    if (shortcut == null) return false;
    return File(shortcut).existsSync();
  }

  static Future<bool> registerWindowsSendTo() async {
    final shortcut = _windowsSendToShortcutPath;
    if (shortcut == null) return false;
    try {
      final exe = Platform.resolvedExecutable;
      final workDir = p.dirname(exe);
      final escapedShortcut = shortcut.replaceAll("'", "''");
      final escapedExe = exe.replaceAll("'", "''");
      final escapedWorkDir = workDir.replaceAll("'", "''");

      final ps =
          '\$ws = New-Object -ComObject WScript.Shell; '
          '\$s = \$ws.CreateShortcut(\'$escapedShortcut\'); '
          '\$s.TargetPath = \'$escapedExe\'; '
          '\$s.WorkingDirectory = \'$escapedWorkDir\'; '
          '\$s.IconLocation = \'$escapedExe,0\'; '
          '\$s.Description = \'Send with OmdaShare\'; '
          '\$s.Save()';
      final res = await Process.run('powershell', ['-NoProfile', '-Command', ps]);
      return res.exitCode == 0 && File(shortcut).existsSync();
    } catch (e, st) {
      AppLogger.error('Failed to register Windows SendTo shortcut', e, st);
      return false;
    }
  }

  static Future<bool> unregisterWindowsSendTo() async {
    final shortcut = _windowsSendToShortcutPath;
    if (shortcut == null) return false;
    try {
      final f = File(shortcut);
      if (await f.exists()) {
        await f.delete();
      }
      return true;
    } catch (e) {
      AppLogger.warning('Failed to remove Windows SendTo shortcut: $e');
      return false;
    }
  }

  // ── Available Disk Space Check ───────────────────────────────────────────

  static Future<int?> getAvailableStorageBytes(String targetPath) async {
    if (kIsWeb) return null;
    try {
      if (Platform.isAndroid) {
        final bytes = await _channel.invokeMethod<num>('getAvailableStorageBytes', {
          'path': targetPath,
        });
        return bytes?.toInt();
      }
      if (Platform.isWindows) {
        final normalized = p.normalize(targetPath);
        if (normalized.startsWith(r'\\')) {
          // UNC network path; skip local drive letter PowerShell query.
          return null;
        }
        final root = p.rootPrefix(normalized);
        final driveLetter = root.replaceAll(RegExp(r'[:\\/]'), '');
        if (!RegExp(r'^[A-Za-z]$').hasMatch(driveLetter)) return null;
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "(Get-PSDrive -Name '$driveLetter').Free",
        ]).timeout(const Duration(seconds: 5));
        if (res.exitCode == 0) {
          return int.tryParse(res.stdout.toString().trim());
        }
      }
    } catch (e) {
      AppLogger.warning('Could not query available storage bytes: $e');
    }
    return null;
  }
}
