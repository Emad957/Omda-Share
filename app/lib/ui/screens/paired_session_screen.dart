import 'dart:math';
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/device_info.dart';
import '../dialogs/clipboard_beam_sheet.dart';
import '../dialogs/smart_5ghz_upgrade_dialog.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_ui.dart';
import 'send_picker_screen.dart';
import 'transfer_screen.dart';

/// Orchestrates tapping a nearby peer on HomeScreen:
/// 1. Upgrades to 5GHz Wi-Fi Direct if either device is on 2.4GHz and both support 5GHz.
/// 2. Sends a pairing request with a 6-digit confirmation code.
/// 3. Enters [PairedSessionScreen] on both devices once accepted.
class PairRoomCoordinator {
  static bool _busy = false;

  static Future<void> connectAndEnterRoom(
    BuildContext context,
    TransferController controller,
    DeviceInfo peer,
  ) async {
    if (_busy) return;
    _busy = true;
    try {
      final upgradeRes = await Smart5GhzUpgradeDialog.prepare5GhzForPairing(
        context: context,
        controller: controller,
        peer: peer,
      );
      if (!context.mounted || upgradeRes == null || upgradeRes.peer == null) {
        return;
      }

      await _enterRoomWithPreparedPeer(
        context: context,
        controller: controller,
        targetPeer: upgradeRes.peer!,
        localIp: upgradeRes.localIp,
      );
    } finally {
      _busy = false;
    }
  }

  /// Directly runs the 6-digit pairing handshake with a peer that was
  /// already connected (e.g., via Desktop Hotspot/QR connect).
  static Future<void> connectPreparedTarget(
    BuildContext context,
    TransferController controller,
    DeviceInfo targetPeer, {
    String? localIp,
  }) async {
    if (_busy) return;
    _busy = true;
    try {
      await _enterRoomWithPreparedPeer(
        context: context,
        controller: controller,
        targetPeer: targetPeer,
        localIp: localIp,
      );
    } finally {
      _busy = false;
    }
  }

  static Future<void> _enterRoomWithPreparedPeer({
    required BuildContext context,
    required TransferController controller,
    required DeviceInfo targetPeer,
    String? localIp,
  }) async {
      final isDirect5Ghz = targetPeer.ipAddresses.any(
        (ip) => ip.startsWith('192.168.49.') || ip.startsWith('192.168.137.'),
      );
      final code = (100000 + Random.secure().nextInt(900000)).toString();

      VoidCallback? cancelRequest;
      bool userCancelled = false;

      final waitingFuture = controller.startPairedRoomHandshake(
        targetPeer: targetPeer,
        code: code,
        localIp: localIp,
        isDirect5Ghz: isDirect5Ghz,
        onCancelHandle: (fn) => cancelRequest = fn,
      );

      if (!context.mounted) return;
      final strings = AppStrings.of(context);
      final rootNav = Navigator.of(context, rootNavigator: true);
      bool dialogOpen = true;

      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (sheetCtx) {
          final theme = Theme.of(sheetCtx);
          final isDark = theme.brightness == Brightness.dark;
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop || userCancelled) return;
              userCancelled = true;
              cancelRequest?.call();
              if (dialogOpen) {
                dialogOpen = false;
                Navigator.pop(sheetCtx);
              }
            },
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      strings.waitingPeerConfirm(targetPeer.name),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.pairingCodeLabel,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                      ),
                    ),
                    const SizedBox(height: 20),
                    PinCodeBoxes(code: code, isDark: isDark),
                    const SizedBox(height: 20),
                    const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton(
                      onPressed: () {
                        if (userCancelled) return;
                        userCancelled = true;
                        cancelRequest?.call();
                        if (dialogOpen) {
                          dialogOpen = false;
                          Navigator.pop(sheetCtx);
                        }
                      },
                      child: Text(strings.cancel),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ).whenComplete(() {
        dialogOpen = false;
      });

      DeviceInfo? pairedPeer;
      Object? handshakeError;
      try {
        pairedPeer = await waitingFuture;
      } catch (e) {
        handshakeError = e;
      } finally {
        if (dialogOpen && rootNav.mounted) {
          dialogOpen = false;
          if (rootNav.canPop()) rootNav.pop();
        }
      }
      if (!context.mounted) return;

      if (handshakeError != null) {
        if (isDirect5Ghz) {
          await controller.disconnectAndCleanup();
        }
        if (!userCancelled && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.couldNotConnectPeer)),
          );
        }
        return;
      }

      if (pairedPeer != null && !userCancelled) {
        if (!PairedSessionScreen.isOpen) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PairedSessionScreen(controller: controller),
            ),
          );
        }
      } else {
        if (isDirect5Ghz) {
          await controller.disconnectAndCleanup();
        }
        if (!userCancelled && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.peerDeclinedPairing)),
          );
        }
      }
  }
}

/// Shared two-way session screen entered by both devices after pairing.
/// Either device can send files or text immediately without re-pairing,
/// and incoming transfers auto-open [TransferScreen] and return here when done.
class PairedSessionScreen extends StatefulWidget {
  static int _openInstances = 0;
  static bool get isOpen => _openInstances > 0;

  final TransferController controller;

  const PairedSessionScreen({super.key, required this.controller});

  @override
  State<PairedSessionScreen> createState() => _PairedSessionScreenState();
}

class _PairedSessionScreenState extends State<PairedSessionScreen> {
  bool _navigatedToTransfer = false;
  bool _leaving = false;
  ModalRoute<dynamic>? _myRoute;

  @override
  void initState() {
    super.initState();
    PairedSessionScreen._openInstances++;
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onControllerChanged());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _myRoute ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    if (PairedSessionScreen._openInstances > 0) {
      PairedSessionScreen._openInstances--;
    }
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _popRoomAndAboveRoutes() {
    if (!mounted) return;
    final nav = Navigator.of(context);
    final myRoute = _myRoute ?? ModalRoute.of(context);
    if (myRoute == null || !myRoute.isActive) return;

    var reachedRoom = false;
    nav.popUntil((route) {
      if (reachedRoom) return true;
      if (identical(route, myRoute)) {
        reachedRoom = true;
        return false; // pop PairedSessionScreen itself, stop on the route underneath
      }
      // Pop any routes above PairedSessionScreen (e.g. TransferScreen, SendPickerScreen),
      // while never popping past the root route (MainShell).
      return route.isFirst;
    });
  }

  void _onControllerChanged() {
    if (!mounted || _leaving) return;

    if (!widget.controller.isInPairedSession) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final strings = AppStrings.of(context);
        final messenger = ScaffoldMessenger.maybeOf(context);
        _popRoomAndAboveRoutes();
        messenger?.showSnackBar(
          SnackBar(content: Text(strings.peerDisconnected)),
        );
      });
      return;
    }

    if (widget.controller.activeSession != null &&
        !_navigatedToTransfer &&
        !TransferScreen.isOpen) {
      _navigatedToTransfer = true;
      final pushedSessionId = widget.controller.activeSession!.sessionId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !widget.controller.isInPairedSession ||
            widget.controller.activeSession == null ||
            TransferScreen.isOpen) {
          _navigatedToTransfer = false;
          return;
        }
        Navigator.of(context)
            .push(
              MaterialPageRoute(
                builder: (_) => TransferScreen(controller: widget.controller),
              ),
            )
            .whenComplete(() {
          _navigatedToTransfer = false;
          if (widget.controller.activeSession?.sessionId == pushedSessionId) {
            widget.controller.clearActiveSession();
          }
        });
      });
    }
  }

  Future<void> _disconnectAndExit() async {
    if (_leaving) return;
    _leaving = true;
    await widget.controller.leavePairedSession();
    _popRoomAndAboveRoutes();
  }

  void _openFilePicker(DeviceInfo peer) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SendPickerScreen(
          controller: widget.controller,
          preSelectedPeer: peer,
          isAddMoreMode: true,
        ),
      ),
    );
  }

  String _bandBadgeText(AppStrings strings) {
    if (widget.controller.pairedViaDirect5Ghz) {
      return strings.direct5GhzBadge;
    }
    final info = widget.controller.wifiBandInfo;
    if (info != null) {
      if (info.is5Ghz) return '5 GHz';
      if (info.band.replaceAll(' ', '') == '2.4GHz') return '2.4 GHz';
      if (info.band == 'Wired') return strings.wired;
    }
    return 'Wi-Fi';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final peer = widget.controller.pairedPeer;
        if (peer == null) {
          return Scaffold(
            backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
            body: const Center(
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          );
        }

        final bandLabel = _bandBadgeText(strings);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _disconnectAndExit();
          },
          child: Scaffold(
            backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                icon: const AppBackIcon(size: 20),
                onPressed: _disconnectAndExit,
              ),
              title: Text(
                strings.pairedRoomTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppLayout.maxContentWidth),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppCard(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: [
                              LeadingAvatar(
                                size: 52,
                                child: DeviceSvgIcon(
                                  deviceType: peer.deviceType,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      peer.name,
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      strings.connectedReadyBothWays,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryContainerOf(context),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: (bandLabel == '5 GHz' ||
                                        bandLabel == '2.4 GHz' ||
                                        bandLabel == 'Wi-Fi')
                                    ? UnitText(
                                        bandLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.onPrimaryContainerOf(
                                            context,
                                          ),
                                        ),
                                      )
                                    : Text(
                                        bandLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.onPrimaryContainerOf(
                                            context,
                                          ),
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: AppActionTile(
                                label: strings.sendFiles,
                                filled: true,
                                height: 140,
                                fontSize: 20,
                                icon: Icons.upload_file_rounded,
                                onTap: () => _openFilePicker(peer),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AppActionTile(
                                label: strings.sendText,
                                filled: false,
                                height: 140,
                                fontSize: 20,
                                icon: Icons.content_paste_go_rounded,
                                onTap: () => ClipboardBeamSheet.show(
                                  context,
                                  widget.controller,
                                  targetPeer: peer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        OutlinedButton.icon(
                          onPressed: _disconnectAndExit,
                          icon: const Icon(Icons.link_off_rounded, size: 18),
                          label: Text(strings.disconnectSession),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppTheme.errorContainerOf(context)
                                .withValues(alpha: 0.08),
                            foregroundColor: AppTheme.errorOf(context),
                            side: BorderSide(
                              color: AppTheme.errorOf(context),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ],
                    ),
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
