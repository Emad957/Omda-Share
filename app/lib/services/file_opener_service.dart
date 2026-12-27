import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../core/app_strings.dart';
import '../core/logger.dart';

enum FileOpenStatus {
  opened,
  installing,
  permissionRequested,
  apkManualInstallRequired,
  fileNotFound,
  error,
}

class FileOpenerService {
  static const MethodChannel _p2pChannel = MethodChannel('com.omdashare.app/p2p');

  /// Opens any file with its associated application or system chooser.
  /// - For APK on Android: launches package installer or requests unknown apps permission.
  /// - For Video, Audio, Docs on Android: launches Intent chooser ("Open with...").
  /// - For Windows/Desktop: opens with default app or Windows open-with dialog.
  static Future<FileOpenStatus> openFile(
    String filePath, {
    String? mimeType,
    bool forceChooser = false,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      AppLogger.warning('Cannot open file, not found on disk: $filePath');
      return FileOpenStatus.fileNotFound;
    }

    try {
      if (Platform.isAndroid) {
        final result = await _p2pChannel.invokeMethod<Map<dynamic, dynamic>>('openFile', {
          'filePath': filePath,
          'mimeType': mimeType,
        });

        final status = result?['status'] as String? ?? 'opened';
        if (status == 'installing') return FileOpenStatus.installing;
        if (status == 'permission_requested') return FileOpenStatus.permissionRequested;
        if (status == 'apk_manual_install_required') {
          return FileOpenStatus.apkManualInstallRequired;
        }
        return FileOpenStatus.opened;
      } else if (Platform.isWindows) {
        if (forceChooser) {
          // Trigger native Windows "How do you want to open this file?" dialog
          final res = await Process.run('rundll32.exe', ['shell32.dll,OpenAs_RunDLL', filePath]);
          return res.exitCode == 0 ? FileOpenStatus.opened : FileOpenStatus.error;
        }
        final res = await Process.run('cmd', ['/c', 'start', '', filePath]);
        return res.exitCode == 0 ? FileOpenStatus.opened : FileOpenStatus.error;
      } else if (Platform.isMacOS) {
        final res = await Process.run('open', [filePath]);
        return res.exitCode == 0 ? FileOpenStatus.opened : FileOpenStatus.error;
      } else if (Platform.isLinux) {
        final res = await Process.run('xdg-open', [filePath]);
        return res.exitCode == 0 ? FileOpenStatus.opened : FileOpenStatus.error;
      } else {
        return FileOpenStatus.error;
      }
    } catch (e, st) {
      AppLogger.error('Failed to open file: $filePath', e, st);
      return FileOpenStatus.error;
    }
  }

  /// Opens the folder in the system file explorer
  static Future<void> openFolder(String folderPath) => openContainingFolder(folderPath);

  /// Opens the folder containing the given file in the system file explorer
  static Future<void> openContainingFolder(String filePathOrDir) async {
    try {
      final isDir = await FileSystemEntity.isDirectory(filePathOrDir);
      final isFile = !isDir && await File(filePathOrDir).exists();
      if (!isDir && !isFile) {
        AppLogger.warning('Cannot open folder, path not found: $filePathOrDir');
        return;
      }
      final dirPath = isDir ? filePathOrDir : File(filePathOrDir).parent.path;

      if (Platform.isAndroid) {
        await _p2pChannel.invokeMethod('openFolder', {
          'folderPath': dirPath,
        });
      } else if (Platform.isWindows) {
        if (isFile) {
          // Select and highlight file in Windows File Explorer (/select,<path> must be a single arg)
          await Process.run('explorer.exe', ['/select,$filePathOrDir']);
        } else {
          await Process.run('explorer.exe', [dirPath]);
        }
      } else if (Platform.isMacOS) {
        if (isDir) {
          await Process.run('open', [dirPath]);
        } else {
          await Process.run('open', ['-R', filePathOrDir]);
        }
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dirPath]);
      }
    } catch (e, st) {
      AppLogger.error('Failed to open folder: $filePathOrDir', e, st);
    }
  }

  /// Opens a file and displays user-friendly UI feedback when a file is missing
  /// or when an APK needs to be installed via the system Files app (e.g. Play Store builds).
  static Future<FileOpenStatus> openFileWithFeedback(
    BuildContext context,
    String filePath, {
    AppStrings? strings,
    String? mimeType,
    bool forceChooser = false,
  }) async {
    final s = strings ?? AppStrings.fromLocale(Localizations.maybeLocaleOf(context));
    final status = await openFile(
      filePath,
      mimeType: mimeType,
      forceChooser: forceChooser,
    );

    if (!context.mounted) return status;

    if (status == FileOpenStatus.apkManualInstallRequired) {
      final fileName = p.basename(filePath);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(s.apkManualInstallTitle),
          content: Text(s.apkManualInstallBody(fileName)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(s.close),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                openContainingFolder(filePath);
              },
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: Text(s.openFolder),
            ),
          ],
        ),
      );
    } else if (status == FileOpenStatus.fileNotFound) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.fileNotFound)),
      );
    }

    return status;
  }
}
