import 'dart:io';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../services/file_opener_service.dart';
import '../../services/history_service.dart';
import '../widgets/app_ui.dart';
import 'radar_discovery_screen.dart';

/// History — one card of past transfers, newest first. Metadata only, no
/// filters and no separate detail screen.
class HistoryScreen extends StatefulWidget {
  final TransferController controller;

  /// When true the screen is rendered inside [MainShell] and draws its own
  /// large header instead of a Material [AppBar].
  final bool embedded;

  const HistoryScreen({
    super.key,
    required this.controller,
    this.embedded = false,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<HistoryItem> _items = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final history = await widget.controller.historyService.getHistory();
    if (mounted) {
      setState(() {
        _items = history;
        _isLoading = false;
      });
    }
  }

  Future<void> _clearAll(AppStrings strings) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.clearHistory),
        content: Text(
          strings.clearHistoryBody,
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorOf(ctx),
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.historyService.clearAll();
    await _loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final clearButton = _items.isEmpty
        ? null
        : IconButton(
            tooltip: strings.clearHistory,
            onPressed: () => _clearAll(strings),
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          );

    Widget body;
    if (_isLoading) {
      body = const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    } else if (_items.isEmpty) {
      body = AppEmptyState(
        icon: Icons.history_rounded,
        title: strings.noHistory,
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _loadHistory,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
          physics: const AlwaysScrollableScrollPhysics(),
          children: _buildGroupedHistory(context, strings),
        ),
      );
    }

    if (widget.embedded) {
      return Scaffold(
        backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  AppHeader(
                    title: strings.history,
                    trailing: clearButton,
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.history),
        actions: [?clearButton],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: body,
        ),
      ),
    );
  }

  List<Widget> _buildGroupedHistory(BuildContext context, AppStrings strings) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    final groups = <String, List<HistoryItem>>{};
    for (final item in _items) {
      final d = DateTime(item.timestamp.year, item.timestamp.month, item.timestamp.day);
      final String label;
      if (d == today) {
        label = strings.today;
      } else if (d == yesterday) {
        label = strings.yesterday;
      } else {
        label = '${d.day}/${d.month}/${d.year}';
      }
      groups.putIfAbsent(label, () => []).add(item);
    }

    final widgets = <Widget>[];
    for (final entry in groups.entries) {
      final batches = _collapseConsecutiveBatches(entry.value);
      widgets.add(AppSectionTitle(entry.key));
      widgets.add(
        AppCard(
          padding: EdgeInsets.zero,
          clip: true,
          child: Column(
            children: [
              for (var i = 0; i < batches.length; i++)
                _historyRow(context, batches[i], i == batches.length - 1),
            ],
          ),
        ),
      );
      widgets.add(const SizedBox(height: 16));
    }
    return widgets;
  }

  List<_HistoryBatch> _collapseConsecutiveBatches(List<HistoryItem> items) {
    final batches = <_HistoryBatch>[];
    for (final item in items) {
      if (batches.isNotEmpty && batches.last.canMerge(item)) {
        batches.last.add(item);
      } else {
        batches.add(_HistoryBatch(item));
      }
    }
    return batches;
  }

  String _formatDateTime(AppStrings strings, DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? strings.pmLabel : strings.amLabel;
    return '${dt.day}/${dt.month}/${dt.year} · $hour:$min $ampm';
  }

  String _formatTimeOnly(AppStrings strings, DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? strings.pmLabel : strings.amLabel;
    return '$hour:$min $ampm';
  }

  String _directionSummary(AppStrings strings, HistoryItem item) {
    if (item.hasSentFiles && item.hasReceivedFiles) {
      return strings.exchangedDirectionLabel;
    }
    return item.hasSentFiles
        ? strings.sentDirectionLabel
        : strings.receivedDirectionLabel;
  }

  Widget _historyRow(BuildContext context, _HistoryBatch batch, bool last) {
    final strings = AppStrings.of(context);
    final item = batch.primary;
    final timeStr = _formatTimeOnly(strings, item.timestamp);
    final sizeStr = FormatUtils.formatBytes(batch.totalBytes);
    final dirLabel = _directionSummary(strings, item);

    final statusSuffix = item.status == 'failed'
        ? ' · ${strings.failedLabel}'
        : item.status == 'cancelled'
            ? ' · ${strings.cancelled}'
            : '';

    final countPart = batch.items.length > 1
        ? '${strings.filesCountLabel(batch.totalFiles)} · ${strings.transfersCountLabel(batch.items.length)}'
        : strings.filesCountLabel(batch.totalFiles);

    final subtitle = '$timeStr · $dirLabel · $countPart · $sizeStr$statusSuffix';

    final isSent = item.hasSentFiles && !item.hasReceivedFiles;
    final iconColor = item.status == 'failed'
        ? AppTheme.errorOf(context)
        : (isSent ? AppTheme.primaryOf(context) : AppTheme.textPrimaryOf(context));

    return AppRow(
      last: last,
      leading: AppAvatar(
        child: DeviceSvgIcon(
          deviceType: item.resolvedDeviceType,
          color: iconColor,
        ),
      ),
      title: item.peerName,
      subtitle: subtitle,
      onTap: () => _openSessionDetails(
        context,
        batch.toMergedItem(),
        deleteIds: batch.items.map((e) => e.id).toList(),
      ),
    );
  }

  Future<void> _openSessionDetails(
    BuildContext context,
    HistoryItem item, {
    List<String>? deleteIds,
  }) async {
    final strings = AppStrings.of(context);
    final existsMap = <String, bool>{};
    final existingPaths = <String>[];
    for (final file in item.files) {
      final path = file.path;
      if (path.isEmpty) continue;
      if (existsMap.containsKey(path)) continue;
      final exists = await File(path).exists();
      existsMap[path] = exists;
      if (exists) existingPaths.add(path);
    }
    if (!context.mounted) return;

    bool actionTaken = false;
    String? feedbackMessage;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final theme = Theme.of(sheetCtx);
            final isDark = theme.brightness == Brightness.dark;
            final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.78;

            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header: Peer device + timestamp + actions
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                      child: Row(
                        children: [
                          LeadingAvatar(
                            size: 48,
                            child: DeviceSvgIcon(
                              deviceType: item.resolvedDeviceType,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.peerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '\u2066${_formatDateTime(strings, item.timestamp)}\u2069 · ${strings.filesCountLabel(item.fileCount)} · \u2066${FormatUtils.formatBytes(item.totalBytes)}\u2069',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark
                                        ? AppTheme.darkMuted
                                        : AppTheme.mutedLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: strings.deleteEntry,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: AppTheme.errorOf(sheetCtx),
                            ),
                            onPressed: () async {
                              if (actionTaken) return;
                              actionTaken = true;
                              Navigator.pop(sheetCtx);
                              for (final id in (deleteIds ?? [item.id])) {
                                await widget.controller.historyService
                                    .deleteEntry(id);
                              }
                              await _loadHistory();
                            },
                          ),
                        ],
                      ),
                    ),

                    if (feedbackMessage != null)
                      Container(
                        margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.errorContainerOf(sheetCtx),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          feedbackMessage!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.errorOf(sheetCtx),
                          ),
                        ),
                      ),

                    if (existingPaths.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.replay_rounded, size: 18),
                          label: Text(strings.sendAgain),
                          onPressed: () async {
                            if (actionTaken) return;
                            actionTaken = true;
                            Navigator.pop(sheetCtx);
                            widget.controller.clearSelectedFiles();
                            await widget.controller
                                .addPathsFromSystem(existingPaths);
                            if (!context.mounted ||
                                widget.controller.selectedFiles.isEmpty) {
                              return;
                            }
                            if (!RadarDiscoveryScreen.isOpen) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RadarDiscoveryScreen(
                                    controller: widget.controller,
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: AppSectionTitle(strings.transferredFilesTitle),
                    ),

                    const Divider(height: 1),

                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                        itemCount: item.files.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final file = item.files[index];
                          final exists = existsMap[file.path] == true;
                          final fileDirText = file.isSender
                              ? strings.sentDirectionLabel
                              : strings.receivedDirectionLabel;
                          final sizePart = file.size > 0
                              ? ' · \u2066${FormatUtils.formatBytes(file.size)}\u2069'
                              : '';

                          return ListTile(
                            leading: _HistoryFilePreview(
                              fileName: file.name,
                              filePath: file.path,
                              exists: exists,
                              isDark: isDark,
                            ),
                            title: Text(
                              middleEllipsis(file.name, maxLength: 32),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              '$fileDirText$sizePart · \u2066${_formatTimeOnly(strings, file.timestamp)}\u2069',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppTheme.darkMuted
                                    : AppTheme.mutedLight,
                              ),
                            ),
                            trailing: !exists
                                ? null
                                : IconButton(
                                    tooltip: strings.openFolder,
                                    icon: const Icon(
                                      Icons.folder_open_rounded,
                                      size: 20,
                                    ),
                                    onPressed: () =>
                                        FileOpenerService.openContainingFolder(
                                      file.path,
                                    ),
                                  ),
                            onTap: !exists
                                ? () {
                                    setSheetState(() {
                                      feedbackMessage = strings.fileNotFound;
                                    });
                                  }
                                : () => FileOpenerService.openFileWithFeedback(
                                      context,
                                      file.path,
                                      strings: strings,
                                    ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Collapses consecutive transfers to the same peer within a day group
/// when they share direction and status.
class _HistoryBatch {
  final List<HistoryItem> items;

  _HistoryBatch(HistoryItem first) : items = [first];

  HistoryItem get primary => items.first;

  int get totalFiles => items.fold(0, (sum, e) => sum + e.fileCount);
  int get totalBytes => items.fold(0, (sum, e) => sum + e.totalBytes);

  bool canMerge(HistoryItem other) {
    final p = primary;
    if (p.peerName != other.peerName) return false;
    if (p.hasSentFiles != other.hasSentFiles ||
        p.hasReceivedFiles != other.hasReceivedFiles) {
      return false;
    }
    if (p.status != other.status) return false;
    // Also require consecutive items to be within 30 minutes or share pairSessionId.
    if (p.pairSessionId.isNotEmpty && p.pairSessionId == other.pairSessionId) {
      return true;
    }
    return p.timestamp.difference(other.timestamp).abs() <=
        const Duration(minutes: 30);
  }

  void add(HistoryItem item) => items.add(item);

  HistoryItem toMergedItem() {
    if (items.length == 1) return primary;
    return HistoryItem(
      id: primary.id,
      sessionId: primary.sessionId,
      pairSessionId: primary.pairSessionId,
      peerName: primary.peerName,
      peerDeviceType: primary.peerDeviceType,
      isSender: primary.isSender,
      hasSentFiles: primary.hasSentFiles,
      hasReceivedFiles: primary.hasReceivedFiles,
      fileCount: totalFiles,
      totalBytes: totalBytes,
      timestamp: primary.timestamp,
      fileNames: [for (final i in items) ...i.fileNames],
      filePaths: [for (final i in items) ...i.filePaths],
      files: [for (final i in items) ...i.files],
      status: primary.status,
    );
  }
}

class _HistoryFilePreview extends StatelessWidget {
  final String fileName;
  final String filePath;
  final bool exists;
  final bool isDark;

  const _HistoryFilePreview({
    required this.fileName,
    required this.filePath,
    required this.exists,
    required this.isDark,
  });

  static const _imageExtensions = {
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'avif',
  };

  static const _videoExtensions = {
    'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp', 'm4v',
  };

  static const _audioExtensions = {
    'mp3', 'aac', 'ogg', 'm4a', 'flac', 'opus', 'wav',
  };

  String get _ext {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }

  IconData get _iconForType {
    if (_imageExtensions.contains(_ext)) return Icons.image_outlined;
    if (_videoExtensions.contains(_ext)) return Icons.movie_outlined;
    if (_audioExtensions.contains(_ext)) return Icons.audiotrack_rounded;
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

  Widget _iconBox(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: isDark
            ? AppTheme.darkSurfaceVariant
            : AppTheme.surfaceVariantLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        _iconForType,
        size: 20,
        color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (exists && _imageExtensions.contains(_ext)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(filePath),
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
}
