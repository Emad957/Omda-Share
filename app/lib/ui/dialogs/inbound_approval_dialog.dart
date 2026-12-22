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
    bool alwaysAccept = false;

    try {
      return await showModalBottomSheet<bool>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setState) {
              final theme = Theme.of(context);
              final isDark = theme.brightness == Brightness.dark;

              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop) return;
                  controller.rejectPendingTransfer();
                  Navigator.pop(ctx, false);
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
                        UnitText(
                          controller.pendingAvailableBytes != null
                              ? '${FormatUtils.formatBytes(manifest.totalBytes)} · ${strings.freeSpaceLabel(FormatUtils.formatBytes(controller.pendingAvailableBytes!))}'
                              : FormatUtils.formatBytes(manifest.totalBytes),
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
                              color: AppTheme.errorContainerOf(context),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.errorOf(context).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.sd_storage_outlined,
                                  size: 18,
                                  color: AppTheme.errorOf(context),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    strings.insufficientDiskSpace,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.errorOf(context),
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
                                  controller.rejectPendingTransfer();
                                  Navigator.pop(ctx, false);
                                },
                                child: Text(strings.reject),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(ctx, true);
                                  controller.approvePendingTransfer(
                                    alwaysTrust: alwaysAccept,
                                  );
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => TransferScreen(
                                        controller: controller,
                                      ),
                                    ),
                                  );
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
    } finally {
      _isShowing = false;
    }
  }
}
