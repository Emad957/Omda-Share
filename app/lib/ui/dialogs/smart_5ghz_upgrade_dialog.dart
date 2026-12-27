import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/device_info.dart';
import '../../transports/lan/hotspot_connector.dart';
import '../screens/preparations_screen.dart';
import '../screens/qr_scanner_screen.dart';

/// Prompts the user to upgrade from a slow 2.4 GHz Wi-Fi link to a direct
/// 5 GHz channel ONLY when both the PC and the target Android phone support 5 GHz.
class Smart5GhzUpgradeDialog {
  static bool _isPresenting = false;

  static Future<void> proceedOrUpgrade({
    required BuildContext context,
    required TransferController controller,
    required DeviceInfo peer,
    required VoidCallback onNavigateToTransfer,
  }) async {
    if (_isPresenting || controller.selectedFiles.isEmpty) return;
    _isPresenting = true;
    try {
      final shouldOffer = await controller.shouldOffer5GhzUpgrade(peer);
      if (!context.mounted) return;

      if (!shouldOffer) {
        onNavigateToTransfer();
        controller.sendToDevice(peer);
        return;
      }

      final strings = AppStrings.of(context);
      bool useQr = false;
      final choice = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _UpgradePromptDialog(
          controller: controller,
          peer: peer,
          strings: strings,
          onUseQr: () {
            useQr = true;
            Navigator.pop(ctx, null);
          },
        ),
      );

      if (!context.mounted) return;

      if (useQr) {
        unawaited(controller.requestPeerOpenReceiveQr(peer));
        await PreparationsScreen.proceed(
          context: context,
          isSender: true,
          onReadyBuilder: () => QrScannerScreen(controller: controller),
        );
        return;
      }

      if (choice == true) {
        // Upgraded & sendToDevice already started inside the dialog
        onNavigateToTransfer();
      } else if (choice == false) {
        // User chose "Continue normally" on 2.4 GHz
        onNavigateToTransfer();
        controller.sendToDevice(peer);
      }
      // choice == null means dismissed — do nothing
    } finally {
      _isPresenting = false;
    }
  }
  /// Offers a 5GHz upgrade before entering a two-way paired room.
  /// Returns `null` if the user closed the dialog without continuing, or a
  /// [HotspotConnectResult] containing the target [DeviceInfo] (and optional
  /// local P2P IP) to pair with.
  static Future<HotspotConnectResult?> prepare5GhzForPairing({
    required BuildContext context,
    required TransferController controller,
    required DeviceInfo peer,
  }) async {
    if (_isPresenting) return null;
    _isPresenting = true;
    try {
      final shouldOffer = await controller.shouldOffer5GhzUpgrade(peer);
      if (!context.mounted) return null;

      if (!shouldOffer) {
        return HotspotConnectResult(success: true, peer: peer);
      }

      final strings = AppStrings.of(context);
      HotspotConnectResult? upgradedResult;
      bool useQr = false;
      final choice = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _UpgradePromptDialog(
          controller: controller,
          peer: peer,
          strings: strings,
          sendOnUpgrade: false,
          onUpgraded: (res) => upgradedResult = res,
          onUseQr: () {
            useQr = true;
            Navigator.pop(ctx, null);
          },
        ),
      );

      if (!context.mounted) return null;

      if (useQr) {
        unawaited(controller.requestPeerOpenReceiveQr(peer));
        final missing = await PreparationsScreen.checkMissingPrerequisites(
          isSender: true,
        );
        if (!context.mounted) return null;
        if (missing.isNotEmpty) {
          final ready = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (prepCtx) => PreparationsScreen(
                isSender: true,
                initialMissing: missing,
                onComplete: () => Navigator.pop(prepCtx, true),
              ),
            ),
          );
          if (ready != true || !context.mounted) return null;
        }
        return await Navigator.push<HotspotConnectResult?>(
          context,
          MaterialPageRoute(
            builder: (_) => QrScannerScreen(
              controller: controller,
              returnPayloadOnly: true,
            ),
          ),
        );
      }

      if (choice == null) return null;
      if (choice == true && upgradedResult != null && upgradedResult!.peer != null) {
        return upgradedResult;
      }
      return HotspotConnectResult(success: true, peer: peer);
    } finally {
      _isPresenting = false;
    }
  }
}

class _UpgradePromptDialog extends StatefulWidget {
  final TransferController controller;
  final DeviceInfo peer;
  final AppStrings strings;
  final bool sendOnUpgrade;
  final void Function(HotspotConnectResult result)? onUpgraded;
  final VoidCallback? onUseQr;

  const _UpgradePromptDialog({
    required this.controller,
    required this.peer,
    required this.strings,
    this.sendOnUpgrade = true,
    this.onUpgraded,
    this.onUseQr,
  });

  @override
  State<_UpgradePromptDialog> createState() => _UpgradePromptDialogState();
}

class _UpgradePromptDialogState extends State<_UpgradePromptDialog> {
  bool _upgrading = false;
  bool _actionTaken = false;
  String _statusText = '';

  Future<void> _startUpgrade() async {
    if (_actionTaken) return;
    _actionTaken = true;
    final s = widget.strings;
    setState(() {
      _upgrading = true;
      _statusText = s.enabling5GhzChannel;
    });

    final res = widget.sendOnUpgrade
        ? await widget.controller.upgradeTo5GhzAndSend(
            widget.peer,
            strings: s,
            onStatus: (msg) {
              if (mounted) setState(() => _statusText = msg);
            },
          )
        : await widget.controller.upgradeTo5GhzOnly(
            widget.peer,
            strings: s,
            onStatus: (msg) {
              if (mounted) setState(() => _statusText = msg);
            },
          );

    if (!mounted) return;
    if (res.success) {
      widget.onUpgraded?.call(res);
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.fallbackCurrentWifi),
        ),
      );
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_upgrading) {
      return PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 18),
                Text(
                  _statusText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: true,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.bolt_rounded,
                color: AppTheme.primaryColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                s.enableMaxSpeed5Ghz,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              onPressed: () {
                if (_actionTaken) return;
                _actionTaken = true;
                Navigator.pop(context);
              },
              icon: const Icon(Icons.close_rounded, size: 20),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
        content: Text(
          s.currentWifiSlow,
          style: TextStyle(
            fontSize: 14,
            color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (_actionTaken) return;
              _actionTaken = true;
              Navigator.pop(context, false);
            },
            child: Text(s.continueNormally),
          ),
          ElevatedButton.icon(
            onPressed: () {
              if (_actionTaken) return;
              // On mobile-to-mobile, upgrading via Receive QR + Send Scanner is
              // the most reliable path to lock in a true 5 GHz Wi-Fi Direct group.
              if ((Platform.isAndroid || Platform.isIOS) &&
                  widget.onUseQr != null) {
                _actionTaken = true;
                widget.onUseQr!();
              } else {
                _startUpgrade();
              }
            },
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(s.enable5Ghz),
          ),
        ],
      ),
    );
  }
}
