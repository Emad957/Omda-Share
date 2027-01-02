import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../controllers/transfer_controller.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/utils.dart';
import '../../domain/models/device_info.dart';
import '../dialogs/smart_5ghz_upgrade_dialog.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_ui.dart';
import 'preparations_screen.dart';
import 'qr_scanner_screen.dart';
import 'transfer_screen.dart';
import 'web_share_screen.dart';

/// Clean radar discovery screen showing nearby Wi-Fi devices floating around
/// the animated radar rings. On mobile, includes a single bottom "Scan QR Code"
/// action; on desktop, renders only the spacious radar.
class RadarDiscoveryScreen extends StatefulWidget {
  static int _openInstances = 0;
  static bool get isOpen => _openInstances > 0;

  final TransferController controller;
  final bool isReceivingMode;

  const RadarDiscoveryScreen({
    super.key,
    required this.controller,
    this.isReceivingMode = false,
  });

  @override
  State<RadarDiscoveryScreen> createState() => _RadarDiscoveryScreenState();
}

class _RadarDiscoveryScreenState extends State<RadarDiscoveryScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    RadarDiscoveryScreen._openInstances++;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    if (RadarDiscoveryScreen._openInstances > 0) {
      RadarDiscoveryScreen._openInstances--;
    }
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _onPeerTapped(BuildContext context, DeviceInfo peer) async {
    if (widget.controller.selectedFiles.isEmpty) {
      final strings = AppStrings.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.noFilesSelected)),
      );
      return;
    }
    await Smart5GhzUpgradeDialog.proceedOrUpgrade(
      context: context,
      controller: widget.controller,
      peer: peer,
      onNavigateToTransfer: () {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => TransferScreen(controller: widget.controller),
          ),
        );
      },
    );
  }

  Future<void> _openQrScanner(BuildContext context) async {
    await PreparationsScreen.proceed(
      context: context,
      isSender: true,
      onReadyBuilder: () => QrScannerScreen(controller: widget.controller),
    );
  }

  void _openWebShare(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WebShareScreen(controller: widget.controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isMobile = Platform.isAndroid || Platform.isIOS;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final peers = widget.controller.discoveredPeers;
        final filesCount = widget.controller.selectedFiles.length;
        final totalBytes = widget.controller.selectedFiles.fold<int>(
          0,
          (sum, f) => sum + f.size,
        );

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const AppBackIcon(size: 20),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(strings.findDevice),
            actions: [
              if (filesCount > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            strings.filesCountLabel(filesCount),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                          const Text(
                            ' · ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                          UnitText(
                            FormatUtils.formatBytes(totalBytes),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final shortest = math.min(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final radarDiameter = math.max(
                            160.0,
                            math.min(isMobile ? 340.0 : 440.0, shortest - 24),
                          );

                          return SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: math.max(0.0, constraints.maxHeight - 24),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                              SizedBox(
                                width: radarDiameter,
                                height: radarDiameter,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.center,
                                  children: [
                                    CustomPaint(
                                      size: Size.square(radarDiameter),
                                      painter: _StaticRadarPainter(
                                        isDark: isDark,
                                      ),
                                    ),
                                    AnimatedBuilder(
                                      animation: _pulseController,
                                      builder: (context, _) {
                                        return CustomPaint(
                                          size: Size.square(radarDiameter),
                                          painter: _RadarPainter(
                                            progress: _pulseController.value,
                                            color: AppTheme.primaryColor,
                                          ),
                                        );
                                      },
                                    ),
                                    // Center device badge
                                    Container(
                                      width: 64,
                                      height: 64,
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryColor,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppTheme.primaryColor
                                                .withValues(alpha: 0.28),
                                            blurRadius: 22,
                                            spreadRadius: 2,
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        widget.controller.myDevice?.deviceType ==
                                                DeviceType.phone
                                            ? Icons.phone_android_rounded
                                            : Icons.laptop_rounded,
                                        color: Colors.white,
                                        size: 28,
                                      ),
                                    ),
                                    // Floating discovered peers around the rings
                                    for (var i = 0; i < peers.length; i++)
                                      _buildFloatingPeer(
                                        context: context,
                                        peer: peers[i],
                                        index: i,
                                        total: peers.length,
                                        radarDiameter: radarDiameter,
                                        isDark: isDark,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                widget.controller.myDevice?.name ?? 'My Device',
                                style: theme.textTheme.titleMedium,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                peers.isEmpty
                                    ? strings.searchingPeers
                                    : strings.tapToConnect,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                            ],
                          ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (isMobile || !widget.isReceivingMode)
                      Container(
                        padding: AppLayout.bottomBarPadding(context),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.darkSurface : Colors.white,
                          border: Border(
                            top: BorderSide(
                              color: isDark
                                  ? AppTheme.darkBorder
                                  : AppTheme.borderLight,
                            ),
                          ),
                        ),
                        child: isMobile
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      onPressed: () => _openQrScanner(context),
                                      icon: const Icon(
                                        Icons.qr_code_scanner_rounded,
                                        size: 20,
                                      ),
                                      label: Text(strings.scanQrCode),
                                    ),
                                  ),
                                  if (!widget.isReceivingMode) ...[
                                    const SizedBox(height: 6),
                                    TextButton.icon(
                                      onPressed: () => _openWebShare(context),
                                      icon: const Icon(
                                        Icons.public_rounded,
                                        size: 18,
                                      ),
                                      label: Text(strings.webShare),
                                    ),
                                  ],
                                ],
                              )
                            : Center(
                                child: OutlinedButton.icon(
                                  onPressed: () => _openWebShare(context),
                                  icon: const Icon(
                                    Icons.public_rounded,
                                    size: 19,
                                  ),
                                  label: Text(strings.webShare),
                                ),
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

  Widget _buildFloatingPeer({
    required BuildContext context,
    required DeviceInfo peer,
    required int index,
    required int total,
    required double radarDiameter,
    required bool isDark,
  }) {
    final double nodeWidth = total > 6 ? 80 : 92;
    const double nodeHeight = 82;
    final center = radarDiameter / 2;

    // Distribute up to 6 peers on the outer ring and any additional peers on an
    // inner ring with an angular offset and generous radial separation.
    final bool useInnerRing = total > 6 && index >= 6;
    final int ringCount = useInnerRing ? (total - 6) : math.min(total, 6);
    final int ringIndex = useInnerRing ? (index - 6) : index;
    final double radius = radarDiameter *
        (useInnerRing ? 0.24 : (total > 6 ? 0.44 : 0.40));
    final double baseAngle = -math.pi / 2 + (useInnerRing ? math.pi / ringCount : 0.0);
    final double angle = baseAngle + (2 * math.pi * ringIndex / ringCount);

    final double left = center + radius * math.cos(angle) - nodeWidth / 2;
    final double top = center + radius * math.sin(angle) - nodeHeight / 2;

    return Positioned(
      left: left,
      top: top,
      width: nodeWidth,
      height: nodeHeight,
      child: _FloatingPeerNode(
        peer: peer,
        isDark: isDark,
        onTap: () => _onPeerTapped(context, peer),
      ),
    );
  }
}

class _FloatingPeerNode extends StatelessWidget {
  final DeviceInfo peer;
  final bool isDark;
  final VoidCallback onTap;

  const _FloatingPeerNode({
    required this.peer,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkCard : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.primaryColor.withValues(alpha: 0.45),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Center(
                child: DeviceSvgIcon(
                  deviceType: peer.deviceType,
                  size: 24,
                  color: AppTheme.primaryColor,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (isDark ? AppTheme.darkCard : Colors.white)
                    .withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                peer.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : AppTheme.textLight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaticRadarPainter extends CustomPainter {
  final bool isDark;

  _StaticRadarPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;
    final paint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.07)
          : Colors.black.withValues(alpha: 0.06)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final factor in [0.35, 0.62, 0.88]) {
      canvas.drawCircle(center, maxRadius * factor, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StaticRadarPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

class _RadarPainter extends CustomPainter {
  final double progress;
  final Color color;

  _RadarPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;

    for (var i = 0; i < 2; i++) {
      final p = (progress + i * 0.5) % 1.0;
      final radius = maxRadius * (0.2 + 0.75 * p);
      final opacity = (1.0 - p).clamp(0.0, 1.0) * 0.35;

      final paint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
