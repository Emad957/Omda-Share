import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../widgets/app_ui.dart';
import 'transfer_screen.dart';

/// Dedicated Receive QR Screen for Windows Desktop —
/// Displays a clean, prominent LAN pairing QR code for the sender to scan.
/// Automatically transitions to TransferScreen as soon as the sender connects.
class ReceiveQrScreen extends StatefulWidget {
  static bool isOpen = false;
  final TransferController controller;

  const ReceiveQrScreen({super.key, required this.controller});

  @override
  State<ReceiveQrScreen> createState() => _ReceiveQrScreenState();
}

class _ReceiveQrScreenState extends State<ReceiveQrScreen>
    with SingleTickerProviderStateMixin {
  bool _sessionNavigated = false;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    ReceiveQrScreen.isOpen = true;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    widget.controller.addListener(_checkSessionStart);
  }

  @override
  void dispose() {
    ReceiveQrScreen.isOpen = false;
    widget.controller.removeListener(_checkSessionStart);
    _pulseController.dispose();
    super.dispose();
  }

  void _checkSessionStart() {
    if (_sessionNavigated || !mounted) return;
    if (widget.controller.activeSession != null) {
      _sessionNavigated = true;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TransferScreen(controller: widget.controller),
        ),
      );
    } else if (widget.controller.hasPendingApproval) {
      // Pop back so HomeScreen's InboundApprovalDialog opens cleanly once and
      // pushes a single TransferScreen upon acceptance.
      _sessionNavigated = true;
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    }
  }

  String _generateQrPayload() {
    final myDevice = widget.controller.myDevice;
    return jsonEncode({
      'type': 'omdashare_peer',
      'id': myDevice?.id ?? 'omdashare_peer',
      'name': myDevice?.name ?? 'OmdaShare Desktop',
      'ips': myDevice?.ipAddresses ?? [],
      'port': myDevice?.port ?? 53318,
      'os': myDevice?.os ?? 'desktop',
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myDevice = widget.controller.myDevice;

    return Scaffold(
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
            child: _buildQrView(strings, isDark, myDevice?.name ?? 'Receiver'),
          ),
        ),
      ),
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
          // ── LAN Status Badge ───────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppTheme.primaryColor.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.bolt_rounded,
                  size: 18,
                  color: AppTheme.primaryColor,
                ),
                const SizedBox(width: 6),
                Text(
                  strings.localNetworkLan,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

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
                      Icons.computer_rounded,
                      size: 20,
                      color: AppTheme.primaryColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      deviceName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF141414),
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
