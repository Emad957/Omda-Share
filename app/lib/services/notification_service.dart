import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:local_notifier/local_notifier.dart';
import '../core/app_strings.dart';
import '../core/logger.dart';
import 'file_opener_service.dart';

class NotificationService {
  static bool _isInitialized = false;

  /// Initializes the local notification service on desktop platforms
  static Future<void> initialize() async {
    if (kIsWeb) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;

    try {
      if (Platform.isWindows) {
        _refreshStaleWindowsShortcut();
      }
      await localNotifier.setup(
        appName: 'OmdaShare',
        shortcutPolicy: ShortcutPolicy.requireCreate,
      );
      _isInitialized = true;
      AppLogger.info('NotificationService initialized successfully for desktop notifications');
    } catch (e) {
      AppLogger.warning('Failed to initialize NotificationService: $e');
    }
  }

  /// Removes a stale Start Menu shortcut so WinToast recreates it with the
  /// current executable path and embedded icon after app updates or moves.
  static void _refreshStaleWindowsShortcut() {
    try {
      final appData = Platform.environment['APPDATA'];
      if (appData == null || appData.isEmpty) return;

      final lnkFile = File(
        '$appData\\Microsoft\\Windows\\Start Menu\\Programs\\OmdaShare.lnk',
      );
      if (!lnkFile.existsSync()) return;

      final exeFile = File(Platform.resolvedExecutable);
      if (!exeFile.existsSync() ||
          lnkFile.lastModifiedSync().isBefore(exeFile.lastModifiedSync())) {
        lnkFile.deleteSync();
      }
    } catch (e) {
      AppLogger.warning('Could not refresh Windows notification shortcut: $e');
    }
  }

  /// Shows a native desktop notification when a transfer completes successfully
  static Future<void> showTransferComplete({
    required String peerName,
    required int fileCount,
    required int totalBytes,
    required bool isSender,
    String? openFolderPath,
    AppStrings? strings,
  }) async {
    if (!_isInitialized || kIsWeb) return;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;

    try {
      final s = strings ?? AppStrings.fromLocale(null);
      final sizeFormatted = _formatBytes(totalBytes);
      final title = isSender ? s.notifSentTitle : s.notifReceivedTitle;
      final body = isSender
          ? s.notifSentBody(fileCount, sizeFormatted, peerName)
          : s.notifReceivedBody(fileCount, sizeFormatted, peerName);

      final hasFolder = openFolderPath != null && openFolderPath.isNotEmpty;
      final notification = LocalNotification(
        title: 'OmdaShare • $title',
        body: body,
        silent: false,
        actions: hasFolder
            ? [
                LocalNotificationAction(
                  text: s.openFolder,
                ),
              ]
            : null,
      );

      notification.onClick = () {
        if (hasFolder) {
          FileOpenerService.openFolder(openFolderPath);
        }
      };

      notification.onClickAction = (actionIndex) {
        if (hasFolder && actionIndex == 0) {
          FileOpenerService.openFolder(openFolderPath);
        }
      };

      await notification.show();
      AppLogger.info('Displayed native desktop completion notification: $title');
    } catch (e) {
      AppLogger.warning('Could not show desktop notification: $e');
    }
  }

  /// Shows a native desktop notification when a transfer fails
  static Future<void> showTransferFailed({
    required String peerName,
    required String errorMessage,
    required bool isSender,
    AppStrings? strings,
  }) async {
    if (!_isInitialized || kIsWeb) return;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;

    try {
      final s = strings ?? AppStrings.fromLocale(null);
      final title = isSender ? s.notifSendFailedTitle : s.notifReceiveFailedTitle;
      final notification = LocalNotification(
        title: 'OmdaShare • $title',
        body: s.notifFailedBody(peerName, errorMessage),
        silent: false,
      );

      await notification.show();
      AppLogger.info('Displayed native desktop failure notification: $title');
    } catch (e) {
      AppLogger.warning('Could not show desktop notification: $e');
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
