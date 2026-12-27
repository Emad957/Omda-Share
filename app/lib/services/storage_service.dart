import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/logger.dart';

class StorageService {
  static const String appFolderName = 'OmdaShare';
  static final RegExp _windowsReservedNames = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );
  static final RegExp _invalidFileNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  String? _customSaveDirectory;

  /// Sets a custom user-chosen save directory
  void setCustomSaveDirectory(String path) {
    _customSaveDirectory = path;
    AppLogger.info('Custom save directory configured: $path');
  }

  static Future<bool> _isDirectoryWritable(Directory dir) async {
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = File(
        p.join(
          dir.path,
          '.omdashare_write_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probe.writeAsBytes(const [0], flush: true);
      if (await probe.exists()) {
        await probe.delete();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Returns the current default download/save directory for transferred files
  Future<String> getSaveDirectory() async {
    if (_customSaveDirectory != null && _customSaveDirectory!.trim().isNotEmpty) {
      final customDir = Directory(_customSaveDirectory!);
      if (await _isDirectoryWritable(customDir)) {
        return customDir.path;
      }
      AppLogger.warning(
        'Custom save directory is not writable: $_customSaveDirectory. Falling back.',
      );
    }

    try {
      if (Platform.isAndroid) {
        // Scoped storage standard directory: /storage/emulated/0/Download/OmdaShare
        final extDir = Directory('/storage/emulated/0/Download/$appFolderName');
        if (await _isDirectoryWritable(extDir)) {
          AppLogger.info('Resolved Android save directory: ${extDir.path}');
          return extDir.path;
        }
        AppLogger.warning(
          'Could not write directly to /storage/emulated/0/Download/$appFolderName. Falling back.',
        );
      }

      final downloadsDir = await getDownloadsDirectory();
      if (downloadsDir != null) {
        final omdaDir = Directory(p.join(downloadsDir.path, appFolderName));
        if (await _isDirectoryWritable(omdaDir)) {
          AppLogger.info('Resolved downloads directory: ${omdaDir.path}');
          return omdaDir.path;
        }
      }

      final appDocDir = await getApplicationDocumentsDirectory();
      final omdaDir = Directory(p.join(appDocDir.path, appFolderName));
      if (await _isDirectoryWritable(omdaDir)) {
        AppLogger.info('Resolved application documents directory: ${omdaDir.path}');
        return omdaDir.path;
      }
    } catch (e, st) {
      AppLogger.error('Failed to resolve save directory', e, st);
    }

    try {
      final appDocDir = await getApplicationDocumentsDirectory();
      final omdaDir = Directory(p.join(appDocDir.path, appFolderName));
      if (!await omdaDir.exists()) {
        await omdaDir.create(recursive: true);
      }
      return omdaDir.path;
    } catch (_) {
      final tempDir = Directory(p.join(Directory.systemTemp.path, appFolderName));
      try {
        if (!await tempDir.exists()) {
          await tempDir.create(recursive: true);
        }
        return tempDir.path;
      } catch (_) {
        return Directory.systemTemp.path;
      }
    }
  }

  /// Generates a sanitized, unique destination path inside [targetDirectory].
  static Future<String> getUniqueFilePath(
    String targetDirectory,
    String fileName,
  ) async {
    final normDir = p.normalize(targetDirectory);
    final normDirAbs = p.normalize(p.absolute(normDir));

    // Strip any directory components (both `/` and `\`) to block traversal.
    var sanitized = p.basename(fileName.replaceAll('\\', '/')).trim();
    sanitized = sanitized.replaceAll(_invalidFileNameChars, '_');
    sanitized = sanitized.replaceAll(RegExp(r'[. ]+$'), '');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      sanitized = 'file';
    }

    final dot = sanitized.lastIndexOf('.');
    var baseName = dot <= 0 ? sanitized : sanitized.substring(0, dot);
    final ext = dot <= 0 ? '' : sanitized.substring(dot);

    baseName = baseName.replaceAll(RegExp(r'[. ]+$'), '');
    if (baseName.isEmpty) {
      baseName = 'file';
    }
    if (_windowsReservedNames.hasMatch(baseName)) {
      baseName = '_$baseName';
    }

    var candidate = p.normalize(p.join(normDir, '$baseName$ext'));
    if (!p.isWithin(normDirAbs, p.normalize(p.absolute(candidate)))) {
      throw ArgumentError('Resolved destination path escapes target directory');
    }

    var counter = 1;
    while (await File(candidate).exists()) {
      candidate = p.normalize(p.join(normDir, '$baseName ($counter)$ext'));
      if (!p.isWithin(normDirAbs, p.normalize(p.absolute(candidate)))) {
        throw ArgumentError('Resolved destination path escapes target directory');
      }
      counter++;
    }

    return candidate;
  }
}
