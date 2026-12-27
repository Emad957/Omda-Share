import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/crypto_utils.dart';
import '../../core/utils.dart';
import '../../domain/models/file_metadata.dart';
import '../../services/file_opener_service.dart';
import '../../services/history_service.dart';
import '../../transports/web/web_transfer_server.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_ui.dart';

class _WebUploadedFile {
  final String name;
  final int bytes;
  final String savedPath;
  final DateTime receivedAt;

  const _WebUploadedFile({
    required this.name,
    required this.bytes,
    required this.savedPath,
    required this.receivedAt,
  });
}

class WebShareScreen extends StatefulWidget {
  final TransferController controller;

  const WebShareScreen({super.key, required this.controller});

  @override
  State<WebShareScreen> createState() => _WebShareScreenState();
}

class _WebShareScreenState extends State<WebShareScreen> {
  WebTransferServer? _webServer;
  List<String> _shareUrls = [];
  String? _saveDirectory;
  final List<_WebUploadedFile> _receivedUploads = [];
  String _lastSyncedFilesSig = '';
  bool _pinEnabled = false;
  String _accessPin = '';
  bool _requireUploadApproval = false;
  StreamSubscription<WebTransferProgress>? _progressSub;
  WebTransferProgress? _liveProgress;
  bool _disposed = false;
  bool _isStarting = false;
  Future<void> _approvalQueue = Future<void>.value();

  String _generatePin() {
    final r = Random.secure();
    return (1000 + r.nextInt(9000)).toString();
  }

  String _filesSignature(List<FileMetadata> files) =>
      files.map((f) => '${f.id}:${f.name}:${f.size}').join('|');

  void _syncSharedFilesWithServer() {
    final server = _webServer;
    if (server == null || !server.isRunning) return;
    final files = widget.controller.selectedFiles;
    final sig = _filesSignature(files);
    if (sig == _lastSyncedFilesSig) return;
    _lastSyncedFilesSig = sig;
    server.updateSharedFiles(files);
  }

  String _formatTimeOfDay(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  void initState() {
    super.initState();
    _accessPin = _generatePin();
    widget.controller.addListener(_syncSharedFilesWithServer);
    _initWebServer();
  }

  Future<void> _initWebServer() async {
    final saveDir = await widget.controller.storageService.getSaveDirectory();
    if (_disposed || !mounted) return;
    setState(() {
      _saveDirectory = saveDir;
    });
    final myDeviceName = widget.controller.myDevice?.name ?? 'OmdaShare PC';
    _webServer = WebTransferServer(
      saveDirectory: saveDir,
      deviceName: myDeviceName,
      accessPin: _pinEnabled ? _accessPin : null,
      onUploadApprovalRequired: (fileName, bytes, clientIp) {
        if (!_requireUploadApproval) return Future.value(true);
        if (_disposed || !mounted) return Future.value(false);
        final completer = Completer<bool>();
        _approvalQueue = _approvalQueue.catchError((_) {}).then((_) async {
          if (!_requireUploadApproval) {
            completer.complete(true);
            return;
          }
          if (_disposed || !mounted) {
            completer.complete(false);
            return;
          }
          bool handled = false;
          final strings = AppStrings.of(context);
          final sizeStr = bytes > 0 ? FormatUtils.formatBytes(bytes) : '';
          bool? result;
          try {
            result = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop || handled) return;
                  handled = true;
                  Navigator.pop(ctx, false);
                },
                child: AlertDialog(
                  title: Text(strings.browserUploadRequest),
                  content: Text(
                    strings.browserUploadQuestion(clientIp, fileName, sizeStr),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        if (handled) return;
                        handled = true;
                        Navigator.pop(ctx, false);
                      },
                      child: Text(strings.reject),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        if (handled) return;
                        handled = true;
                        Navigator.pop(ctx, true);
                      },
                      child: Text(strings.accept),
                    ),
                  ],
                ),
              ),
            );
          } finally {
            if (!completer.isCompleted) {
              completer.complete(result ?? false);
            }
          }
        });
        return completer.future;
      },
      onUploadCompleted: (fileName, bytes, savedPath) {
        final now = DateTime.now();
        widget.controller.historyService.addEntry(
          HistoryItem(
            id: CryptoUtils.generateSessionToken(8),
            sessionId: 'web_${now.millisecondsSinceEpoch}',
            pairSessionId: '',
            peerName: 'Web Share',
            peerDeviceType: 'desktop',
            isSender: false,
            hasSentFiles: false,
            hasReceivedFiles: true,
            fileCount: 1,
            totalBytes: bytes,
            timestamp: now,
            fileNames: [fileName],
            filePaths: [savedPath],
            files: [
              HistoryFileEntry(
                name: fileName,
                path: savedPath,
                size: bytes,
                isSender: false,
                timestamp: now,
              ),
            ],
            status: 'completed',
          ),
        );
        if (!mounted) return;
        setState(() {
          _receivedUploads.insert(
            0,
            _WebUploadedFile(
              name: fileName,
              bytes: bytes,
              savedPath: savedPath,
              receivedAt: now,
            ),
          );
        });
        final strings = AppStrings.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.browserFileReceived(
                fileName,
                FormatUtils.formatBytes(bytes),
              ),
            ),
          ),
        );
      },
    );

    _progressSub?.cancel();
    _progressSub = _webServer!.progressStream.listen((p) {
      if (!mounted) return;
      setState(() {
        _liveProgress = p.active ? p : null;
      });
    });

    if (widget.controller.selectedFiles.isNotEmpty) {
      await _startSharing();
    }
  }

  Future<void> _cleanupServerResources() async {
    try {
      await _webServer?.stop();
    } catch (_) {}
  }

  Future<void> _startSharing() async {
    final server = _webServer;
    if (server == null || _isStarting || _disposed || server.isRunning) return;
    _isStarting = true;

    try {
      final files = widget.controller.selectedFiles;
      _lastSyncedFilesSig = _filesSignature(files);
      await server.start(files);
      if (_disposed || !mounted) {
        await _cleanupServerResources();
        return;
      }
      final urls = await server.getShareUrls();
      if (_disposed || !mounted) {
        await _cleanupServerResources();
        return;
      }
      setState(() {
        _shareUrls = urls;
      });
    } catch (e) {
      await _cleanupServerResources();
      if (!_disposed && mounted) {
        final strings = AppStrings.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.failedStartWebServer(e)),
          ),
        );
      }
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _stopSharing() async {
    await _cleanupServerResources();
    if (_disposed || !mounted) return;
    setState(() {
      _shareUrls = [];
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _progressSub?.cancel();
    widget.controller.removeListener(_syncSharedFilesWithServer);
    _webServer?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isRunning = _webServer?.isRunning == true;
    final primaryUrl = _shareUrls.isNotEmpty ? _shareUrls.first : null;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final files = widget.controller.selectedFiles;

        return Scaffold(
          appBar: AppBar(
            title: Text(strings.webShare),
            actions: [
              if (isRunning)
                TextButton(
                  onPressed: _stopSharing,
                  child: Text(
                    strings.stopWebShare,
                    style: const TextStyle(
                      color: AppTheme.errorColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: ListView(
                  padding: AppLayout.pagePadding(context, top: 8, bottom: 28),
                  children: [
                    // ── Status ────────────────────────────────────
                    AppCard(
                      borderColor: isRunning
                          ? AppTheme.successColor.withValues(alpha: 0.35)
                          : null,
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: (isRunning
                                      ? AppTheme.successColor
                                      : AppTheme.primaryColor)
                                  .withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              isRunning
                                  ? Icons.wifi_tethering_rounded
                                  : Icons.info_outline_rounded,
                              color: isRunning
                                  ? AppTheme.successColor
                                  : AppTheme.primaryColor,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isRunning
                                      ? strings.webShareActive
                                      : strings.webShare,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: isRunning
                                        ? AppTheme.successColor
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    if (isRunning && primaryUrl != null) ...[
                      // ── QR ──────────────────────────────────────
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isDark
                                  ? AppTheme.darkBorder
                                  : AppTheme.borderLight,
                            ),
                          ),
                          child: QrImageView(
                            data: primaryUrl,
                            version: QrVersions.auto,
                            size: 210,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: primaryUrl));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(strings.urlCopied),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppTheme.darkCard
                                : AppTheme.chipLight,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.link_rounded,
                                size: 18,
                                color: AppTheme.primaryColor,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: UnitText(
                                  primaryUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: AppTheme.primaryColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.copy_rounded,
                                size: 15,
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.4),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_shareUrls.length > 1) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: _shareUrls.skip(1).map((altUrl) {
                            return ActionChip(
                              avatar: const Icon(Icons.link_rounded, size: 14),
                              label: UnitText(
                                altUrl,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: altUrl));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(strings.urlCopied)),
                                );
                              },
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (_liveProgress != null) ...[
                        AppCard(
                          borderColor: AppTheme.primaryColor.withValues(alpha: 0.35),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    _liveProgress!.isUpload
                                        ? Icons.download_rounded
                                        : Icons.upload_rounded,
                                    size: 18,
                                    color: AppTheme.primaryColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _liveProgress!.isUpload
                                          ? strings.webReceivingLabel
                                          : strings.webSendingLabel,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        color: AppTheme.primaryColor,
                                      ),
                                    ),
                                  ),
                                  UnitText(
                                    _liveProgress!.totalBytes > 0
                                        ? '${(_liveProgress!.progress * 100).round()}%'
                                        : FormatUtils.formatBytes(_liveProgress!.transferredBytes),
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _liveProgress!.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: _liveProgress!.totalBytes > 0
                                      ? _liveProgress!.progress
                                      : null,
                                  minHeight: 6,
                                  backgroundColor: AppTheme.progressTrackOf(context),
                                  valueColor: const AlwaysStoppedAnimation(
                                    AppTheme.primaryColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              UnitText(
                                '${FormatUtils.formatSpeed(_liveProgress!.speedBytesPerSec)}'
                                '${_liveProgress!.totalBytes > 0 ? ' · ${FormatUtils.formatBytes(_liveProgress!.transferredBytes)} / ${FormatUtils.formatBytes(_liveProgress!.totalBytes)}' : ''}',
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 17,
                              color: AppTheme.primaryColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.proxyNotice,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.controller.is24GhzWarning) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.warningColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.speed_rounded,
                                size: 17,
                                color: AppTheme.warningColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.slow24GhzTip,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                    ] else ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _startSharing,
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: Text(strings.startWebShare),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => widget.controller.pickFiles(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(strings.selectFiles),
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],

                    // ── Received from Browser ──────────────────────
                    if (isRunning || _receivedUploads.isNotEmpty) ...[
                      AppSectionTitle(
                        '${strings.webReceivedFiles} (${_receivedUploads.length})',
                        trailing: _saveDirectory == null
                            ? null
                            : TextButton.icon(
                                onPressed: () =>
                                    FileOpenerService.openContainingFolder(
                                  _saveDirectory!,
                                ),
                                icon: const Icon(
                                  Icons.folder_open_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  strings.openFolder,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                      ),
                      AppCard(
                        padding: EdgeInsets.zero,
                        clip: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_saveDirectory != null)
                              InkWell(
                                onTap: () =>
                                    FileOpenerService.openContainingFolder(
                                  _saveDirectory!,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.folder_outlined,
                                        size: 18,
                                        color: AppTheme.primaryColor,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              strings.savedToFolder,
                                              style: theme.textTheme.labelSmall,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _saveDirectory!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (_saveDirectory != null)
                              Divider(
                                height: 1,
                                color: isDark
                                    ? AppTheme.darkDivider
                                    : AppTheme.dividerLight,
                              ),
                            if (_receivedUploads.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 16,
                                ),
                                child: Text(
                                  strings.noWebUploadsYet,
                                  style: theme.textTheme.bodySmall,
                                  textAlign: TextAlign.center,
                                ),
                              )
                            else
                              for (var i = 0;
                                  i < _receivedUploads.length;
                                  i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: isDark
                                        ? AppTheme.darkDivider
                                        : AppTheme.dividerLight,
                                  ),
                                InkWell(
                                  onTap: () =>
                                      FileOpenerService.openFileWithFeedback(
                                    context,
                                    _receivedUploads[i].savedPath,
                                    strings: strings,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: AppTheme.successColor
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: const Icon(
                                            Icons.download_done_rounded,
                                            color: AppTheme.successColor,
                                            size: 19,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                _receivedUploads[i].name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style:
                                                    theme.textTheme.titleSmall,
                                              ),
                                              Text(
                                                '${FormatUtils.formatBytes(_receivedUploads[i].bytes)} · ${_formatTimeOfDay(_receivedUploads[i].receivedAt)}',
                                                style:
                                                    theme.textTheme.labelSmall,
                                              ),
                                              Text(
                                                _receivedUploads[i].savedPath,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.labelSmall
                                                    ?.copyWith(
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: strings.openFile,
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(
                                            Icons.open_in_new_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () => FileOpenerService
                                              .openFileWithFeedback(
                                            context,
                                            _receivedUploads[i].savedPath,
                                            strings: strings,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: strings.openFolder,
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(
                                            Icons.folder_outlined,
                                            size: 18,
                                          ),
                                          onPressed: () => FileOpenerService
                                              .openContainingFolder(
                                            _receivedUploads[i].savedPath,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],

                    // ── Web Share Security Options ────────────────
                    AppCard(
                      padding: EdgeInsets.zero,
                      clip: true,
                      child: Column(
                        children: [
                          SwitchListTile.adaptive(
                            secondary: const Icon(Icons.lock_outline_rounded, size: 20),
                            title: Text(
                              strings.protectWithPin,
                              style: theme.textTheme.titleSmall,
                            ),
                            subtitle: _pinEnabled
                                ? Text(
                                    strings.currentPinLabel(_accessPin),
                                    style: const TextStyle(
                                      color: AppTheme.primaryColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : null,
                            value: _pinEnabled,
                            onChanged: (val) {
                              setState(() {
                                _pinEnabled = val;
                                if (val && _accessPin.isEmpty) {
                                  _accessPin = _generatePin();
                                }
                              });
                              _webServer?.setAccessPin(
                                _pinEnabled ? _accessPin : null,
                              );
                            },
                          ),
                          Divider(
                            height: 1,
                            color: isDark
                                ? AppTheme.darkDivider
                                : AppTheme.dividerLight,
                          ),
                          SwitchListTile.adaptive(
                            secondary: const Icon(Icons.verified_user_outlined, size: 20),
                            title: Text(
                              strings.confirmBrowserUploads,
                              style: theme.textTheme.titleSmall,
                            ),
                            value: _requireUploadApproval,
                            onChanged: (val) {
                              setState(() => _requireUploadApproval = val);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),

                    // ── Files ─────────────────────────────────────
                    AppSectionTitle(
                      '${strings.allFiles} (${files.length})',
                      trailing: TextButton.icon(
                        onPressed: () => widget.controller.pickFiles(),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: Text(
                          strings.selectFiles,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),

                    if (files.isEmpty)
                      AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 26,
                        ),
                        child: Center(
                          child: Text(
                            strings.noFilesSelected,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      )
                    else
                      AppCard(
                        padding: EdgeInsets.zero,
                        clip: true,
                        child: Column(
                          children: [
                            for (var i = 0; i < files.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: isDark
                                      ? AppTheme.darkDivider
                                      : AppTheme.dividerLight,
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppTheme.darkBorder
                                            : AppTheme.chipLight,
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.insert_drive_file_outlined,
                                        color: AppTheme.primaryColor,
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            files[i].name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall,
                                          ),
                                          UnitText(
                                            FormatUtils.formatBytes(
                                              files[i].size,
                                            ),
                                            style: theme.textTheme.labelSmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        widget.controller
                                            .removeSelectedFile(files[i].id);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
