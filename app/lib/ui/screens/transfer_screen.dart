import 'dart:io';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/logger.dart';
import '../../core/utils.dart';
import '../../domain/models/device_info.dart';
import '../../domain/models/file_metadata.dart';
import '../../domain/models/transfer_session.dart';
import '../../services/file_opener_service.dart';
import '../widgets/app_ui.dart';
import 'send_picker_screen.dart';

/// Transfer — one number, one bar, one line of context, then the files.
///
/// Before the first byte arrives the big number is replaced by what is
/// actually happening ("waiting for Ahmed to accept"), because a frozen 0 %
/// for a minute is what makes people force-quit the app.
class TransferScreen extends StatefulWidget {
  static int _openInstances = 0;
  static bool get isOpen => _openInstances > 0;

  final TransferController controller;

  const TransferScreen({super.key, required this.controller});

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  bool _closing = false;

  TransferController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    TransferScreen._openInstances++;
  }

  @override
  void dispose() {
    if (TransferScreen._openInstances > 0) {
      TransferScreen._openInstances--;
    }
    super.dispose();
  }

  void _safePop() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    }
  }

  Future<void> _closeSessionAndPop() async {
    if (_closing) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _closing = true;
    try {
      await controller.finishActiveScreenSession();
      if (mounted) _safePop();
    } finally {
      if (mounted) _closing = false;
    }
  }

  Widget _buildGroupedFilesList(
    TransferSession session,
    bool isDark,
    AppStrings strings,
  ) {
    final Map<String, List<FileMetadata>> folderGroups = {};
    final List<FileMetadata> standalone = [];

    for (final f in session.manifest.files) {
      final slashIdx = f.relativePath.indexOf('/');
      if (slashIdx > 0) {
        final root = f.relativePath.substring(0, slashIdx);
        folderGroups.putIfAbsent(root, () => []).add(f);
      } else {
        standalone.add(f);
      }
    }

    final folderEntries = folderGroups.entries.toList();
    final totalEntries = folderEntries.length + standalone.length;

    return ListView.builder(
      itemCount: totalEntries,
      itemBuilder: (context, idx) {
        final isLast = idx == totalEntries - 1;
        if (idx < folderEntries.length) {
          final entry = folderEntries[idx];
          return _FolderRow(
            folderName: entry.key,
            files: entry.value,
            session: session,
            last: isLast,
            isDark: isDark,
            strings: strings,
          );
        }
        final f = standalone[idx - folderEntries.length];
        return _FileRow(
          file: f,
          status: session.fileStatuses[f.id] ?? FileTransferStatus.pending,
          progress: session.fileProgress(f.id),
          localPath: session.fileLocalPaths[f.id] ?? f.localAbsolutePath,
          last: isLast,
          isDark: isDark,
          strings: strings,
        );
      },
    );
  }

  Future<void> _confirmAndCancel(AppStrings strings, String body) async {
    if (_closing) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    bool dialogHandled = false;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.cancelTransferConfirm),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () {
              if (dialogHandled) return;
              dialogHandled = true;
              Navigator.pop(ctx, false);
            },
            child: Text(strings.keepTransferring),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorOf(ctx),
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () {
              if (dialogHandled) return;
              dialogHandled = true;
              Navigator.pop(ctx, true);
            },
            child: Text(strings.yesCancel),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await _closeSessionAndPop();
    }
  }

  Future<void> _retryFailedSession(
    TransferSession session,
    List<FileMetadata> retryableFiles,
    AppStrings strings,
  ) async {
    if (_closing || retryableFiles.isEmpty) return;
    _closing = true;
    try {
      final existing = <FileMetadata>[];
      for (final f in retryableFiles) {
        final path = f.localAbsolutePath;
        if (path != null && path.isNotEmpty && await File(path).exists()) {
          existing.add(f);
        }
      }
      if (!mounted) return;
      if (existing.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.fileNotFound)),
        );
        return;
      }
      controller.clearSelectedFiles();
      controller.addFiles(existing);
      await controller.sendToDevice(session.peerDevice);
    } finally {
      if (mounted) _closing = false;
    }
  }

  Future<void> _handleBackPress(bool isRunning, AppStrings strings) async {
    if (isRunning) {
      await _confirmAndCancel(strings, strings.cancelDisconnectBody);
    } else {
      await _closeSessionAndPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final session = controller.activeSession;

        if (session == null) {
          // The screen is pushed a moment before the session exists; show that
          // we are starting instead of flashing a completed state.
          return Scaffold(
            backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
            body: SafeArea(
              child: Stack(
                children: [
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: IconButton(
                        icon: const AppBackIcon(size: 20),
                        onPressed: _safePop,
                      ),
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          strings.startingEllipsis,
                          style: TextStyle(
                            fontSize: 15,
                            color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final isConnecting = session.status == TransferStatus.connecting;
        final isWaitingApproval =
            session.status == TransferStatus.waitingApproval;
        final isTransferring = session.status == TransferStatus.transferring;
        final isCompleted = session.status == TransferStatus.completed;
        final isFailed = session.status == TransferStatus.failed;
        final isCancelled = session.status == TransferStatus.cancelled;
        final isPeerCancelled = isCancelled && session.errorMessage == 'PEER_CANCELLED';
        final isPaused = session.status == TransferStatus.paused;
        final isRunning =
            isConnecting || isWaitingApproval || isTransferring || isPaused;
        final isStreaming = isTransferring &&
            session.stage == TransferStage.streaming;
        final isVerifying = isTransferring &&
            session.stage == TransferStage.verifying;

        final peerName = session.isSender
            ? session.peerDevice.name
            : session.manifest.senderDevice.name;

        final String title;
        if (isCompleted) {
          title = strings.completed;
        } else if (isFailed) {
          title = strings.failed;
        } else if (session.status == TransferStatus.cancelled) {
          title = strings.cancelled;
        } else {
          title = session.isSender
              ? strings.sendingToPeer(peerName)
              : strings.receivingFromPeer(peerName);
        }

        // ── The one line under the bar ──────────────────────────────
        late final String contextLine;
        if (isCompleted) {
          contextLine =
              '${strings.filesCountLabel(session.totalFiles)} · ${FormatUtils.formatBytes(session.totalBytes)}';
        } else if (isFailed) {
          contextLine = session.errorMessage ?? strings.connectionLost;
        } else if (isCancelled) {
          contextLine = isPeerCancelled
              ? strings.peerCancelledTransfer(peerName)
              : strings.transferCancelled;
        } else if (isPaused) {
          contextLine = strings.paused;
        } else if (isStreaming) {
          final eta = session.etaSeconds > 0
              ? ' · ${strings.timeLeftLabel(FormatUtils.formatDuration(session.etaSeconds))}'
              : '';
          // Show active link band truthfully (showing both sides if they differ).
          final bandInfo = controller.wifiBandInfo;
          final bandName = bandInfo?.band ?? '';
          String fmtBand(String raw) {
            final compact = raw.replaceAll(' ', '').toLowerCase();
            if (compact == '5ghz') return '5 GHz';
            if (compact == '6ghz') return '6 GHz';
            if (compact == '2.4ghz') return '2.4 GHz';
            return '';
          }

          final localBandLabel = bandInfo != null
              ? (bandInfo.is5Ghz
                  ? fmtBand(bandName.isEmpty ? '5GHz' : bandName)
                  : fmtBand(bandName))
              : '';
          final matchedPeer = controller.discoveredPeers
              .cast<DeviceInfo?>()
              .firstWhere(
                (p) => p?.id == session.peerDevice.id,
                orElse: () => null,
              );
          final peerBandLabel = fmtBand(
            matchedPeer != null && matchedPeer.wifiBand != 'unknown'
                ? matchedPeer.wifiBand
                : session.peerDevice.wifiBand,
          );

          String bandHint = '';
          if (localBandLabel.isNotEmpty &&
              peerBandLabel.isNotEmpty &&
              localBandLabel != peerBandLabel) {
            bandHint = ' · $localBandLabel ↔ $peerBandLabel';
          } else if (localBandLabel.isNotEmpty) {
            bandHint = ' · $localBandLabel';
          } else if (peerBandLabel.isNotEmpty) {
            bandHint = ' · $peerBandLabel';
          } else if (bandName == 'Wired') {
            final mbps = bandInfo!.linkSpeedMbps > 0 ? ' ${bandInfo.linkSpeedMbps}Mbps' : '';
            bandHint = ' · ${strings.wired}$mbps';
          }
          contextLine =
              '${FormatUtils.formatSpeed(session.currentSpeedBytesPerSec)}$eta$bandHint';
        } else {
          contextLine = session.getStageDescription(strings);
        }

        final heroNumber = '${(session.progress * 100).round()}%';
        final showNumber = isStreaming ||
            isVerifying ||
            isPaused ||
            isCompleted ||
            isFailed ||
            isCancelled ||
            session.transferredBytes > 0;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await _handleBackPress(isRunning, strings);
          },
          child: Scaffold(
            backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
            body: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    children: [
                      // ── Header ──────────────────────────────────────
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const AppBackIcon(size: 20),
                              onPressed: () => _handleBackPress(isRunning, strings),
                            ),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ── Numbers ─────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showNumber)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                UnitText(
                                  heroNumber,
                                  style: TextStyle(
                                    fontSize: 72,
                                    fontWeight: FontWeight.w700,
                                    height: 1,
                                    letterSpacing: -1.5,
                                    color: AppTheme.textPrimaryOf(context),
                                  ),
                                ),
                                if (isCompleted) ...[
                                  const SizedBox(width: 16),
                                  Container(
                                    width: 56,
                                    height: 56,
                                    decoration: BoxDecoration(
                                      color:
                                          AppTheme.primaryContainerOf(context),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 30,
                                      color: AppTheme.primaryOf(context),
                                    ),
                                  ),
                                ],
                              ],
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                contextLine,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                  color: isDark
                                      ? AppTheme.darkText
                                      : AppTheme.textLight,
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: showNumber
                                ? LinearProgressIndicator(
                                    value: session.progress,
                                    minHeight: 8,
                                    backgroundColor:
                                        AppTheme.progressTrackOf(context),
                                    valueColor: AlwaysStoppedAnimation(
                                      (isFailed || isCancelled)
                                          ? AppTheme.errorOf(context)
                                          : AppTheme.primaryOf(context),
                                    ),
                                  )
                                : LinearProgressIndicator(
                                    minHeight: 8,
                                    backgroundColor:
                                        AppTheme.progressTrackOf(context),
                                    valueColor: AlwaysStoppedAnimation(
                                      AppTheme.primaryOf(context),
                                    ),
                                  ),
                          ),
                          if (showNumber) ...[
                            const SizedBox(height: 10),
                            Text(
                              contextLine,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: (isFailed || isCancelled)
                                    ? AppTheme.errorOf(context)
                                    : AppTheme.textSecondaryOf(context),
                              ),
                            ),
                          ],
                          if (isRunning &&
                              controller.is24GhzWarning &&
                              !(session.activeEndpoint ?? '').contains('192.168.49.') &&
                              !(session.activeEndpoint ?? '').contains('192.168.43.') &&
                              !(session.activeEndpoint ?? '').contains('192.168.137.')) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 14,
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    strings.slow24GhzTip,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.35,
                                      color: AppTheme.textSecondaryOf(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // ── Files ───────────────────────────────────────
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(context).size.height * 0.48,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                          child: AppCard(
                            padding: EdgeInsets.zero,
                            clip: true,
                            child: _buildGroupedFilesList(session, isDark, strings),
                          ),
                        ),
                      ),
                    ),

                    // ── Queued Files Banner (if added during transfer) ─
                    if (controller.queuedFiles.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryContainerOf(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.primaryOf(context).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 18, color: AppTheme.primaryOf(context)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.queueWaitingBanner(controller.queuedFiles.length),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.onPrimaryContainerOf(context),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: controller.clearQueuedFiles,
                            ),
                          ],
                        ),
                      ),

                    // ── Bottom action ───────────────────────────────
                    _BottomAction(
                      session: session,
                      strings: strings,
                      controller: controller,
                      isRunning: isRunning,
                      isCompleted: isCompleted,
                      isFailed: isFailed,
                      isDark: isDark,
                      onCancelPressed: () =>
                          _confirmAndCancel(strings, strings.cancelTransferBody),
                      onDonePressed: _closeSessionAndPop,
                      onRetryPressed: (files) =>
                          _retryFailedSession(session, files, strings),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  }
}

class _BottomAction extends StatelessWidget {
  final TransferSession session;
  final AppStrings strings;
  final TransferController controller;
  final bool isRunning;
  final bool isCompleted;
  final bool isFailed;
  final bool isDark;
  final VoidCallback onCancelPressed;
  final VoidCallback onDonePressed;
  final ValueChanged<List<FileMetadata>> onRetryPressed;

  const _BottomAction({
    required this.session,
    required this.strings,
    required this.controller,
    required this.isRunning,
    required this.isCompleted,
    required this.isFailed,
    required this.isDark,
    required this.onCancelPressed,
    required this.onDonePressed,
    required this.onRetryPressed,
  });

  void _openPicker(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SendPickerScreen(
          controller: controller,
          preSelectedPeer: session.peerDevice,
          isAddMoreMode: true,
        ),
      ),
    );
  }

  Widget _compactLabel(String text) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
      );

  @override
  Widget build(BuildContext context) {
    final retryableFiles = (isFailed && session.isSender)
        ? session.manifest.files
            .where((f) => (f.localAbsolutePath ?? '').isNotEmpty)
            .toList()
        : const <FileMetadata>[];
    final canRetry = retryableFiles.isNotEmpty;

    Widget bar(List<Widget> children) => Container(
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkSurface : AppTheme.bgLight,
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Row(children: children),
        );

    if (isRunning) {
      final isPaused = session.status == TransferStatus.paused;
      final canPause = session.status == TransferStatus.transferring || isPaused;
      return bar([
        // Cancel button
        Expanded(
          flex: 3,
          child: OutlinedButton(
            onPressed: onCancelPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.errorOf(context),
              side: BorderSide(
                color: AppTheme.errorOf(context).withValues(alpha: 0.5),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            ),
            child: _compactLabel(strings.cancel),
          ),
        ),
        if (canPause) ...[
          const SizedBox(width: 8),
          // Pause / Resume button
          Expanded(
            flex: 3,
            child: OutlinedButton.icon(
              onPressed: () async {
                if (isPaused) {
                  await controller.resumeTransfer();
                } else {
                  await controller.pauseTransfer();
                }
              },
              icon: Icon(
                isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                size: 18,
              ),
              label: _compactLabel(
                isPaused ? strings.resume : strings.pause,
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              ),
            ),
          ),
        ],
        if (session.isSender) ...[
          const SizedBox(width: 8),
          // Add Files button (sender only)
          Expanded(
            flex: 4,
            child: ElevatedButton.icon(
              onPressed: () => _openPicker(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: _compactLabel(strings.addFiles),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              ),
            ),
          ),
        ],
      ]);
    }

    if (canRetry) {
      return bar([
        Expanded(
          child: ElevatedButton(
            onPressed: () => onRetryPressed(retryableFiles),
            child: _compactLabel(strings.retry),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton(
            onPressed: onDonePressed,
            child: _compactLabel(strings.done),
          ),
        ),
      ]);
    }

    final hasReceived = session.fileLocalPaths.isNotEmpty || !session.isSender;

    return bar([
      // 1. Send More Files (Both sender and receiver can send more!)
      Expanded(
        flex: 5,
        child: ElevatedButton.icon(
          onPressed: () => _openPicker(context),
          icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
          label: _compactLabel(
            session.isSender ? strings.sendMore : strings.sendFiles,
          ),
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
          ),
        ),
      ),
      const SizedBox(width: 8),

      // 2. Open Folder (Desktop only — hidden on mobile)
      if (hasReceived && !Platform.isAndroid && !Platform.isIOS) ...[
        Expanded(
          flex: 4,
          child: OutlinedButton.icon(
            onPressed: () => _openReceivedFolder(),
            icon: const Icon(Icons.folder_open_rounded, size: 18),
            label: _compactLabel(strings.openFolder),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],

      // 3. Done / Disconnect
      Expanded(
        flex: 3,
        child: OutlinedButton(
          onPressed: onDonePressed,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          ),
          child: _compactLabel(strings.done),
        ),
      ),
    ]);
  }

  Future<void> _openReceivedFolder() async {
    final paths =
        session.fileLocalPaths.values.where((p) => p.isNotEmpty).toList();
    final target = paths.isNotEmpty
        ? paths.first
        : await controller.storageService.getSaveDirectory();
    if (target.isEmpty) return;
    try {
      await FileOpenerService.openContainingFolder(target);
    } catch (e) {
      AppLogger.info('Could not open folder: $e');
    }
  }
}

class _FolderRow extends StatelessWidget {
  final String folderName;
  final List<FileMetadata> files;
  final TransferSession session;
  final bool last;
  final bool isDark;
  final AppStrings strings;

  const _FolderRow({
    required this.folderName,
    required this.files,
    required this.session,
    required this.last,
    required this.isDark,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    int totalBytes = 0;
    double weightedProgress = 0;
    bool anyFailed = false;
    bool allCompleted = true;
    bool anyActive = false;

    for (final f in files) {
      totalBytes += f.size;
      final st = session.fileStatuses[f.id] ?? FileTransferStatus.pending;
      final p = session.fileProgress(f.id);
      weightedProgress += p * (f.size > 0 ? f.size : 1);
      if (st == FileTransferStatus.failed) anyFailed = true;
      if (st != FileTransferStatus.completed) allCompleted = false;
      if (st == FileTransferStatus.transferring) anyActive = true;
    }

    final denom = totalBytes > 0 ? totalBytes : files.length;
    final folderProgress = denom > 0 ? (weightedProgress / denom).clamp(0.0, 1.0) : 0.0;

    final String statusLabel;
    final Color statusColor;
    if (anyFailed) {
      statusLabel = strings.failedLabel;
      statusColor = AppTheme.errorOf(context);
    } else if (allCompleted) {
      statusLabel = strings.done;
      statusColor = AppTheme.primaryOf(context);
    } else if (anyActive || folderProgress > 0) {
      statusLabel = '${(folderProgress * 100).round()}%';
      statusColor = AppTheme.primaryOf(context);
    } else {
      statusLabel = '';
      statusColor = AppTheme.textSecondaryOf(context);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.folder_rounded,
                  color: Colors.amber,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppTheme.darkText : AppTheme.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.folderSummary(files.length, FormatUtils.formatBytes(totalBytes)),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                      ),
                    ),
                  ],
                ),
              ),
              if (statusLabel.isNotEmpty)
                (statusLabel.endsWith('%')
                    ? UnitText(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      )
                    : Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      )),
            ],
          ),
        ),
        if (!last)
          Divider(
            height: 1,
            indent: 68,
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.05),
          ),
      ],
    );
  }
}

class _FileRow extends StatefulWidget {
  final FileMetadata file;
  final FileTransferStatus status;
  final double progress;
  final String? localPath;
  final bool last;
  final bool isDark;
  final AppStrings strings;

  const _FileRow({
    required this.file,
    required this.status,
    required this.progress,
    required this.localPath,
    required this.last,
    required this.isDark,
    required this.strings,
  });

  @override
  State<_FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<_FileRow> {
  static const _imageExtensions = {
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'avif',
  };

  static const _videoExtensions = {
    'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp', 'm4v',
  };

  static const _audioExtensions = {
    'mp3', 'aac', 'ogg', 'm4a', 'flac', 'opus', 'wav',
  };

  bool _fileExists = false;
  String? _checkedPath;
  FileTransferStatus? _checkedStatus;

  @override
  void initState() {
    super.initState();
    _refreshFileExists();
  }

  @override
  void didUpdateWidget(covariant _FileRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.localPath != widget.localPath ||
        oldWidget.status != widget.status) {
      _refreshFileExists();
    }
  }

  void _refreshFileExists() {
    final path = widget.localPath;
    if (path == null || path.isEmpty) {
      if (_fileExists || _checkedPath != path) {
        _checkedPath = path;
        _checkedStatus = widget.status;
        _fileExists = false;
      }
      return;
    }
    if (_checkedPath == path && _checkedStatus == widget.status) return;
    _checkedPath = path;
    _checkedStatus = widget.status;
    File(path).exists().then((exists) {
      if (!mounted || _checkedPath != path) return;
      if (exists != _fileExists) {
        setState(() => _fileExists = exists);
      }
    }).catchError((_) {});
  }

  String get _ext {
    final dot = widget.file.name.lastIndexOf('.');
    if (dot < 0 || dot == widget.file.name.length - 1) return '';
    return widget.file.name.substring(dot + 1).toLowerCase();
  }

  bool get _isImage => _imageExtensions.contains(_ext);
  bool get _isVideo => _videoExtensions.contains(_ext);
  bool get _isAudio => _audioExtensions.contains(_ext);

  IconData get _fallbackIcon {
    if (_isVideo) return Icons.movie_outlined;
    if (_isAudio) return Icons.audiotrack_rounded;
    switch (_ext) {
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'apk':
        return Icons.android_rounded;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Icons.folder_zip_outlined;
      case 'doc':
      case 'docx':
        return Icons.description_outlined;
      case 'xls':
      case 'xlsx':
        return Icons.table_chart_outlined;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  /// A 40 dp preview: the real picture when we have it, a type icon otherwise.
  Widget _preview(BuildContext context) {
    final path = widget.localPath;
    if (_isImage && _fileExists && path != null && path.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(
          File(path),
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          cacheWidth: 120,
          errorBuilder: (_, _, _) => _iconBox(context),
        ),
      );
    }
    return _iconBox(context);
  }

  Widget _iconBox(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariantOf(context),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        _fallbackIcon,
        size: 20,
        color: AppTheme.textSecondaryOf(context),
      ),
    );
  }

  void _open(BuildContext context) {
    final path = widget.localPath;
    if (path == null || path.isEmpty) return;
    FileOpenerService.openFileWithFeedback(
      context,
      path,
      strings: widget.strings,
    ).catchError((Object e) {
      AppLogger.info('Could not open $path: $e');
      return FileOpenStatus.fileNotFound;
    });
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.textSecondaryOf(context);
    final primary = AppTheme.primaryOf(context);
    final strings = widget.strings;
    final status = widget.status;

    late final String label;
    late final Color color;
    switch (status) {
      case FileTransferStatus.transferring:
        label = '${(widget.progress * 100).round()}%';
        color = primary;
      case FileTransferStatus.verifying:
        label = strings.checking;
        color = muted;
      case FileTransferStatus.completed:
        label = strings.done;
        color = primary;
      case FileTransferStatus.failed:
        label = strings.failedLabel;
        color = AppTheme.errorOf(context);
      case FileTransferStatus.cancelled:
        label = strings.cancelled;
        color = muted;
      case FileTransferStatus.pending:
        label = strings.waiting;
        color = muted;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _fileExists ? () => _open(context) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: widget.last
                ? null
                : Border(
                    bottom: BorderSide(
                      color: widget.isDark
                          ? AppTheme.darkDivider
                          : AppTheme.dividerLight,
                    ),
                  ),
          ),
          child: Row(
            children: [
              _preview(context),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        widget.file.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          color: AppTheme.textPrimaryOf(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    UnitText(
                      FormatUtils.formatBytes(widget.file.size),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (status == FileTransferStatus.completed) ...[
                    Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: color,
                    ),
                    const SizedBox(width: 4),
                  ],
                  status == FileTransferStatus.transferring
                      ? UnitText(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                        )
                      : Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: status == FileTransferStatus.completed
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: color,
                          ),
                        ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
