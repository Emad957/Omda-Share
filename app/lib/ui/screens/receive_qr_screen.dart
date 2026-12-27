import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/transfer_session.dart';
import '../widgets/app_ui.dart';
import 'transfer_screen.dart';

/// Dedicated Receive QR Screen —
/// Starts a 5GHz Wi-Fi Direct group by default and displays a clean, prominent
/// QR code for the sender to scan. Automatically transitions to TransferScreen
/// as soon as the sender connects and transfer begins.
class ReceiveQrScreen extends StatefulWidget {
  static int _openInstances = 0;
  static bool get isOpen => _openInstances > 0;
  final TransferController controller;

  const ReceiveQrScreen({super.key, required this.controller});

  @override
  State<ReceiveQrScreen> createState() => _ReceiveQrScreenState();
}

class _ReceiveQrScreenState extends State<ReceiveQrScreen>
    with SingleTickerProviderStateMixin {
  bool _isInitializing = true;
  bool _startingGroup = false;
  bool _sessionNavigated = false;
  bool _cleanedUp = false;
  ModalRoute<dynamic>? _myRoute;

  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    ReceiveQrScreen._openInstances++;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    widget.controller.addListener(_checkSessionStart);
    _startGroup();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _myRoute ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    if (ReceiveQrScreen._openInstances > 0) {
      ReceiveQrScreen._openInstances--;
    }
    widget.controller.removeListener(_checkSessionStart);
    _pulseController.dispose();
    _cleanupGroup();
    super.dispose();
  }

  void _cleanupGroup() {
    if (_cleanedUp) return;
    // Only tear down the group if no active session or paired room is running over it.
    final active = widget.controller.activeSession;
    final hasRunningSession = active != null &&
        (active.status == TransferStatus.connecting ||
            active.status == TransferStatus.transferring ||
            active.status == TransferStatus.paused);
    if (!_sessionNavigated &&
        !hasRunningSession &&
        !widget.controller.isInPairedSession) {
      _cleanedUp = true;
    }
  }

  void _checkSessionStart() {
    if (_sessionNavigated || !mounted) return;
    final active = widget.controller.activeSession;
    final hasLiveSession = active != null &&
        (active.status == TransferStatus.connecting ||
            active.status == TransferStatus.transferring ||
            active.status == TransferStatus.paused);
    if (hasLiveSession) {
      _sessionNavigated = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context);
        final myRoute = _myRoute ?? ModalRoute.of(context);
        if (myRoute != null && !myRoute.isActive) return;
        if (TransferScreen.isOpen) {
          if (myRoute != null && myRoute.isActive) {
            nav.removeRoute(myRoute);
          }
          return;
        }
        if (myRoute == null || myRoute.isCurrent) {
          nav.pushReplacement(
            MaterialPageRoute(
              builder: (_) => TransferScreen(controller: widget.controller),
            ),
          );
        } else {
          nav.removeRoute(myRoute);
          nav.push(
            MaterialPageRoute(
              builder: (_) => TransferScreen(controller: widget.controller),
            ),
          );
        }
      });
    } else if (widget.controller.hasPendingApproval) {
      // Remove only ReceiveQrScreen so TransferController's InboundApprovalDialog
      // (which may already be stacked on top) is never accidentally popped.
      _sessionNavigated = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context);
        final myRoute = _myRoute ?? ModalRoute.of(context);
        if (myRoute == null || !myRoute.isActive) return;
        if (myRoute.isCurrent) {
          if (nav.canPop()) nav.pop();
        } else {
          nav.removeRoute(myRoute);
        }
      });
    }
  }

  Future<void> _startGroup() async {
    if (_startingGroup) return;
    _startingGroup = true;
    try {
      setState(() {
        _isInitializing = true;
      });
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    } finally {
      _startingGroup = false;
    }
  }

  String _generateQrPayload() {
    final myDevice = widget.controller.myDevice;
    final port = myDevice?.port ?? 53318;
    final deviceId = myDevice?.id ?? 'omdashare_peer';
    final deviceName = myDevice?.name ?? 'OmdaShare Device';
    final deviceOs = myDevice?.os ?? (Platform.isAndroid ? 'android' : 'desktop');

    return jsonEncode({
      'type': 'omdashare_peer',
      'id': deviceId,
      'name': deviceName,
      'ips': myDevice?.ipAddresses ?? [],
      'port': port,
      'os': deviceOs,
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myDevice = widget.controller.myDevice;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _cleanupGroup();
      },
      child: Scaffold(
        backgroundColor: isDark ? AppTheme.darkBackground : AppTheme.bgLight,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: AppBackIcon(
              color: isDark ? Colors.white : AppTheme.textLight,
              size: 20,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            strings.receiveFiles,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : AppTheme.textLight,
            ),
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _isInitializing
                  ? _buildInitializingView(strings, isDark)
                  : _buildQrView(strings, isDark, myDevice?.name ?? 'Receiver'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInitializingView(AppStrings strings, bool isDark) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(
            strokeWidth: 3.5,
            valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primaryColor),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          strings.starting5GhzDirect,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : AppTheme.textLight,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          strings.configuringReceiverGroup,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
          ),
        ),
      ],
    );
  }

  Widget _buildQrView(
    AppStrings strings,
    bool isDark,
    String deviceName,
  ) {
    final payload = _generateQrPayload();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── Status Badge ───────────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.orange.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.bolt_rounded,
                  size: 18,
                  color: Colors.orange,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    strings.localNetworkLan,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.orange,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ── QR Code Card ───────────────────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                SizedBox(
                  width: 230,
                  height: 230,
                  child: QrImageView(
                    data: payload,
                    version: QrVersions.auto,
                    backgroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.phone_android_rounded,
                      size: 20,
                      color: AppTheme.primaryColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        deviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF141414),
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.controller.myDevice != null &&
                    widget.controller.myDevice!.ipAddresses.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF4F4F2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'IP: ${widget.controller.myDevice!.ipAddresses.first}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: Color(0xFF6B6B66),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 32),

          // ── Pulsing Waiting Status ─────────────────────────
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) {
              final scale = 1.0 + (_pulseController.value * 0.08);
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.qr_code_scanner_rounded,
                      color: AppTheme.primaryColor,
                      size: 28,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            strings.scanQrWithSender,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : AppTheme.textLight,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.scanQrSub,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
            ),
          ),
        ],
      ),
    );
  }
}
