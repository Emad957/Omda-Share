import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../core/logger.dart';

class StorageService {
  static const String appFolderName = 'OmdaShare';
  String? _customSaveDirectory;

  /// Sets a custom user-chosen save directory
  void setCustomSaveDirectory(String path) {
    _customSaveDirectory = path;
    AppLogger.info('Custom save directory configured: $path');
  }

  /// Returns the current default download/save directory for transferred files
  Future<String> getSaveDirectory() async {
    if (_customSaveDirectory != null && Directory(_customSaveDirectory!).existsSync()) {
      return _customSaveDirectory!;
    }

    try {
      if (Platform.isAndroid) {
        // Scoped storage standard directory: /storage/emulated/0/Download/OmdaShare
        final extDir = Directory('/storage/emulated/0/Download/$appFolderName');
        try {
          if (!await extDir.exists()) {
            await extDir.create(recursive: true);
          }
          AppLogger.info('Resolved Android save directory: ${extDir.path}');
          return extDir.path;
        } catch (e) {
          AppLogger.warning('Could not write directly to /storage/emulated/0/Download/$appFolderName: $e. Falling back to application documents.');
        }
      }

      final downloadsDir = await getDownloadsDirectory();
      if (downloadsDir != null) {
        final omdaDir = Directory('${downloadsDir.path}/$appFolderName');
        if (!await omdaDir.exists()) {
          await omdaDir.create(recursive: true);
        }
        AppLogger.info('Resolved downloads directory: ${omdaDir.path}');
        return omdaDir.path;
      }

      final appDocDir = await getApplicationDocumentsDirectory();
      final omdaDir = Directory('${appDocDir.path}/$appFolderName');
      if (!await omdaDir.exists()) {
        await omdaDir.create(recursive: true);
      }
      AppLogger.info('Resolved application documents directory: ${omdaDir.path}');
      return omdaDir.path;
    } catch (e, st) {
      AppLogger.error('Failed to resolve save directory', e, st);
      final fallback = Directory.current.path;
      return fallback;
    }
  }

  /// Generates a unique destination path if a file with the same name already exists
  static Future<String> getUniqueFilePath(String targetDirectory, String fileName) async {
    final dot = fileName.lastIndexOf('.');
    final baseName = dot == -1 ? fileName : fileName.substring(0, dot);
    final ext = dot == -1 ? '' : fileName.substring(dot);

    var candidate = '$targetDirectory/$fileName';
    var counter = 1;

    while (await File(candidate).exists()) {
      candidate = '$targetDirectory/$baseName ($counter)$ext';
      counter++;
    }

    return candidate;
  }
}
