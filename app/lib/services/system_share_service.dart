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
  static bool _handlerRegistered = false;

  static void listenForIncomingShares(void Function(SharedPayload payload) onShare) {
    _onShareListener = onShare;
    if (_handlerRegistered || kIsWeb || !Platform.isAndroid) return;
    _handlerRegistered = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedPayload') {
        final payload = _parseAndroidPayload(call.arguments);
        if (payload != null && !payload.isEmpty) {
          _onShareListener?.call(payload);
        }
      }
    });
  }

  static Future<SharedPayload?> consumeInitialPayload(List<String> cliArgs) async {
    if (kIsWeb) return null;

    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMethod<dynamic>('getInitialSharedPayload');
        return _parseAndroidPayload(raw);
      } catch (e) {
        AppLogger.warning('Failed to query initial shared payload: $e');
        return null;
      }
    }

    if (Platform.isWindows && cliArgs.isNotEmpty) {
      final validPaths = <String>[];
      for (final arg in cliArgs) {
        final cleaned = arg.trim();
        if (cleaned.isEmpty || cleaned.startsWith('-')) continue;
        if (FileSystemEntity.typeSync(cleaned) != FileSystemEntityType.notFound) {
          validPaths.add(cleaned);
        }
      }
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
  static ServerSocket? _windowsIpcServer;

  static List<String> _extractValidCliPaths(List<String> cliArgs) {
    final validPaths = <String>[];
    for (final arg in cliArgs) {
      final cleaned = arg.trim();
      if (cleaned.isEmpty || cleaned.startsWith('-')) continue;
      if (FileSystemEntity.typeSync(cleaned) != FileSystemEntityType.notFound) {
        validPaths.add(cleaned);
      }
    }
    return validPaths;
  }

  /// If OmdaShare is already running on Windows and this process was launched
  /// via Explorer's right-click menu with file/folder args, forwards them to
  /// the running instance and returns `true` so this duplicate process can exit.
  static Future<bool> tryForwardCliArgsToRunningInstance(List<String> cliArgs) async {
    if (kIsWeb || !Platform.isWindows || cliArgs.isEmpty) return false;
    final validPaths = _extractValidCliPaths(cliArgs);
    if (validPaths.isEmpty) return false;

    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _windowsIpcPort,
        timeout: const Duration(milliseconds: 450),
      );
      socket.write(jsonEncode({'paths': validPaths}));
      await socket.flush();
      await socket.close();
      return true;
    } catch (_) {
      return false;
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
          final bytes = await socket.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
          final raw = utf8.decode(bytes).trim();
          if (raw.isEmpty) return;
          final map = jsonDecode(raw) as Map<String, dynamic>;
          final paths = (map['paths'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              [];
          if (paths.isNotEmpty) {
            _onShareListener?.call(SharedPayload(rawPaths: paths));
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
      return !isWindowsContextMenuRegistered();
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
      } else if (isWindowsContextMenuRegistered()) {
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
        final root = p.rootPrefix(p.normalize(targetPath));
        final driveLetter = root.replaceAll(RegExp(r'[:\\/]'), '');
        if (driveLetter.isEmpty) return null;
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "(Get-PSDrive -Name '$driveLetter').Free",
        ]);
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
