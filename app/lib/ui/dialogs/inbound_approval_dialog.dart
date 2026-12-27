import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../domain/models/file_manifest.dart';
import '../screens/transfer_screen.dart';
import '../widgets/app_ui.dart';

/// Incoming request — a sheet over the current screen: who is sending, how
/// much, a PIN block, and two buttons. Nothing else.
class InboundApprovalDialog {
  static bool _isShowing = false;

  static Future<bool?> show(
    BuildContext context,
    TransferController controller,
    FileManifest manifest,
  ) async {
    if (_isShowing) return null;
    _isShowing = true;

    final strings = AppStrings.of(context);
    final navigator = Navigator.of(context);
    bool alwaysAccept = false;
    bool handled = false;
    bool? result;

    try {
      result = await showModalBottomSheet<bool>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (innerContext, setState) {
              final theme = Theme.of(innerContext);
              final isDark = theme.brightness == Brightness.dark;
              final availableBytes = controller.pendingAvailableBytes;

              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop || handled) return;
                  handled = true;
                  controller.rejectPendingTransfer();
                  Navigator.pop(sheetContext, false);
                },
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Who and how much ──────────────────────
                        Text(
                          strings.inboundWantsToSend(
                            manifest.senderDevice.name,
                            manifest.totalFiles,
                          ),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (availableBytes != null)
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              UnitText(
                                FormatUtils.formatBytes(manifest.totalBytes),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? AppTheme.darkMuted
                                      : AppTheme.mutedLight,
                                ),
                              ),
                              Text(
                                ' · ${strings.freeSpaceLabel('\u2066${FormatUtils.formatBytes(availableBytes)}\u2069')}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? AppTheme.darkMuted
                                      : AppTheme.mutedLight,
                                ),
                              ),
                            ],
                          )
                        else
                          UnitText(
                            FormatUtils.formatBytes(manifest.totalBytes),
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? AppTheme.darkMuted
                                  : AppTheme.mutedLight,
                            ),
                          ),

                        if (controller.hasInsufficientDiskSpace) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.errorContainerOf(innerContext),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.errorOf(innerContext)
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.sd_storage_outlined,
                                  size: 18,
                                  color: AppTheme.errorOf(innerContext),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    strings.insufficientDiskSpace,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.errorOf(innerContext),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 20),

                        // ── PIN ───────────────────────────────────
                        PinCodeBoxes(code: manifest.pairingCode, isDark: isDark),

                        const SizedBox(height: 20),

                        Row(
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.4),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.alwaysAcceptFromDevice,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? AppTheme.darkMuted
                                      : AppTheme.mutedLight,
                                ),
                              ),
                            ),
                            Switch(
                              value: alwaysAccept,
                              onChanged: (v) =>
                                  setState(() => alwaysAccept = v),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // ── Actions ───────────────────────────────
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  if (handled) return;
                                  handled = true;
                                  controller.rejectPendingTransfer();
                                  Navigator.pop(sheetContext, false);
                                },
                                child: Text(strings.reject),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  if (handled) return;
                                  handled = true;
                                  Navigator.pop(sheetContext, true);
                                  controller.approvePendingTransfer(
                                    alwaysTrust: alwaysAccept,
                                  );
                                  if (navigator.mounted &&
                                      !TransferScreen.isOpen) {
                                    navigator.push(
                                      MaterialPageRoute(
                                        builder: (_) => TransferScreen(
                                          controller: controller,
                                        ),
                                      ),
                                    );
                                  }
                                },
                                child: Text(strings.accept),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
      return result;
    } finally {
      if (!handled && result == null && controller.hasPendingApproval) {
        controller.rejectPendingTransfer();
      }
      _isShowing = false;
    }
  }
}
