import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../widgets/app_ui.dart';

/// The prerequisite items required for high-speed Wi-Fi Direct and discovery.
enum PrerequisiteType {
  wifi,
  locationService,
  nearbyPermission,
  storagePermission,
  cameraPermission,
}

/// Preparations screen — mirrors the reference design:
/// Shows a clean vector illustration and ONLY the missing prerequisites,
/// each with a direct "OPEN" action. Re-evaluates automatically on app resume.
class PreparationsScreen extends StatefulWidget {
  final bool isSender;
  final List<PrerequisiteType> initialMissing;
  final VoidCallback onComplete;

  const PreparationsScreen({
    super.key,
    required this.isSender,
    required this.initialMissing,
    required this.onComplete,
  });

  /// Check which prerequisites are currently unsatisfied.
  /// Desktop platforms (Windows, Linux, macOS) satisfy all prerequisites.
  static Future<List<PrerequisiteType>> checkMissingPrerequisites({
    required bool isSender,
  }) async {
    return [];
  }

  static bool _isProceeding = false;

  /// Smart Auto-Skip:
  /// Evaluates prerequisites. If all are met, navigates directly to [onReadyBuilder].
  /// Otherwise, opens [PreparationsScreen] with only the missing items.
  static Future<void> proceed({
    required BuildContext context,
    required bool isSender,
    required Widget Function() onReadyBuilder,
  }) async {
    if (_isProceeding) return;
    _isProceeding = true;
    try {
      final missing = await checkMissingPrerequisites(isSender: isSender);
      if (!context.mounted) return;

      if (missing.isEmpty) {
        // Auto-Skip: All satisfied!
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => onReadyBuilder()),
        );
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PreparationsScreen(
              isSender: isSender,
              initialMissing: missing,
              onComplete: () {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => onReadyBuilder()),
                );
              },
            ),
          ),
        );
      }
    } finally {
      _isProceeding = false;
    }
  }

  @override
  State<PreparationsScreen> createState() => _PreparationsScreenState();
}

class _PreparationsScreenState extends State<PreparationsScreen>
    with WidgetsBindingObserver {
  late List<PrerequisiteType> _missingItems;
  bool _isChecking = false;
  bool _needsRecheck = false;
  bool _autoCompleted = false;
  bool _completedCalled = false;
  Timer? _autoCompleteTimer;

  @override
  void initState() {
    super.initState();
    _missingItems = List.from(widget.initialMissing);
    WidgetsBinding.instance.addObserver(this);
    // Double-check immediately on mount
    _refreshPrerequisites();
  }

  @override
  void dispose() {
    _autoCompleteTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPrerequisites();
    }
  }

  void _invokeComplete() {
    if (_completedCalled || !mounted) return;
    _completedCalled = true;
    _autoCompleteTimer?.cancel();
    widget.onComplete();
  }

  Future<void> _refreshPrerequisites() async {
    if (_autoCompleted || _completedCalled) return;
    if (_isChecking) {
      _needsRecheck = true;
      return;
    }
    _isChecking = true;

    try {
      final updated = await PreparationsScreen.checkMissingPrerequisites(
        isSender: widget.isSender,
      );

      if (!mounted) return;

      setState(() {
        _missingItems = updated;
      });

      if (updated.isEmpty && !_autoCompleted && !_completedCalled) {
        _autoCompleted = true;
        _autoCompleteTimer?.cancel();
        _autoCompleteTimer = Timer(
          const Duration(milliseconds: 350),
          _invokeComplete,
        );
      }
    } finally {
      _isChecking = false;
      if (_needsRecheck && mounted && !_autoCompleted && !_completedCalled) {
        _needsRecheck = false;
        unawaited(_refreshPrerequisites());
      }
    }
  }

  Future<void> _handleAction(PrerequisiteType type) async {
    await _refreshPrerequisites();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allReady = _missingItems.isEmpty;

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBackground : Colors.white,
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
          strings.preparationsTitle,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : AppTheme.textLight,
          ),
        ),
        centerTitle: false,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    // ── Illustration ─────────────────────────────
                    SizedBox(
                      height: 190,
                      child: Center(
                        child: CustomPaint(
                          size: const Size(220, 180),
                          painter: _PreparationsGraphicPainter(isDark: isDark),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Missing items list ───────────────────────
                    if (_missingItems.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                        decoration: BoxDecoration(
                          color: AppTheme.successColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppTheme.successColor,
                              size: 28,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                strings.preparationsComplete,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: AppTheme.successColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _missingItems.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 16),
                        itemBuilder: (context, index) {
                          final item = _missingItems[index];
                          return _buildPrerequisiteTile(
                            item: item,
                            strings: strings,
                            isDark: isDark,
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),

            // ── Bottom Next Button ───────────────────────────────
            Container(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkSurface : Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: allReady
                      ? _invokeComplete
                      : () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(strings.enableRequiredOptions),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: allReady
                        ? AppTheme.primaryColor
                        : (isDark ? const Color(0xFF2A2A26) : const Color(0xFFE2E4E8)),
                    foregroundColor: allReady
                        ? Colors.white
                        : (isDark ? const Color(0xFF6E6E6A) : const Color(0xFF9E9E9E)),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    strings.next,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrerequisiteTile({
    required PrerequisiteType item,
    required AppStrings strings,
    required bool isDark,
  }) {
    final IconData icon;
    final String title;
    final String subtitle;

    switch (item) {
      case PrerequisiteType.wifi:
        icon = Icons.wifi_rounded;
        title = strings.turnOnWifi;
        subtitle = strings.turnOnWifiDesc;
        break;
      case PrerequisiteType.locationService:
        icon = Icons.location_on_rounded;
        title = strings.openGps;
        subtitle = strings.openGpsDesc;
        break;
      case PrerequisiteType.nearbyPermission:
        icon = Icons.near_me_rounded;
        title = strings.nearbyPerm;
        subtitle = strings.nearbyPermDesc;
        break;
      case PrerequisiteType.cameraPermission:
        icon = Icons.qr_code_scanner_rounded;
        title = strings.cameraPerm;
        subtitle = strings.cameraPermDesc;
        break;
      case PrerequisiteType.storagePermission:
        icon = Icons.folder_open_rounded;
        title = strings.storagePerm;
        subtitle = strings.storagePermDesc;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : const Color(0xFFF0F0EE),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTheme.primaryOf(context),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: AppTheme.onPrimaryOf(context), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : AppTheme.textLight,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 20,
                      color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.primaryContainerOf(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextButton(
                  onPressed: () => _handleAction(item),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    strings.openBtn,
                    style: TextStyle(
                      color: AppTheme.onPrimaryContainerOf(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 48, end: 12),
            child: Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: isDark ? AppTheme.darkMuted : AppTheme.mutedLight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter that renders the sleek phone & toggle illustration
/// shown in the user's reference screenshot.
class _PreparationsGraphicPainter extends CustomPainter {
  final bool isDark;
  _PreparationsGraphicPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = isDark ? const Color(0xFF8E8E88) : const Color(0xFF4A4A48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final bluePaint = Paint()
      ..color = isDark ? AppTheme.darkPrimary : AppTheme.primaryColor
      ..style = PaintingStyle.fill;

    final yellowPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..style = PaintingStyle.fill;

    final lightFill = Paint()
      ..color = isDark ? const Color(0xFF262624) : const Color(0xFFF4F4F2)
      ..style = PaintingStyle.fill;

    final greenPaint = Paint()
      ..color = const Color(0xFF10B981)
      ..style = PaintingStyle.fill;

    // 1. Phone outline (center left)
    final phoneRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.22, 12, size.width * 0.42, 155),
      const Radius.circular(16),
    );
    canvas.drawRRect(phoneRect, strokePaint);

    // Speaker notch
    canvas.drawLine(
      Offset(size.width * 0.38, 20),
      Offset(size.width * 0.48, 20),
      strokePaint..strokeWidth = 2.5,
    );
    strokePaint.strokeWidth = 2.0;

    // Inner toggle cards on phone screen
    // Top card (active toggle)
    final card1 = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.18, 38, size.width * 0.50, 36),
      const Radius.circular(8),
    );
    canvas.drawRRect(card1, Paint()..color = isDark ? const Color(0xFF1E293B) : Colors.white..style = PaintingStyle.fill);
    canvas.drawRRect(card1, strokePaint);

    // Active switch pill inside card 1
    final switchPill = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.52, 45, 34, 20),
      const Radius.circular(10),
    );
    canvas.drawRRect(switchPill, bluePaint);
    // Switch knob
    canvas.drawCircle(Offset(size.width * 0.52 + 24, 55), 7.5, Paint()..color = Colors.white);

    // Middle toggle card (skeleton)
    final card2 = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.26, 88, size.width * 0.34, 26),
      const Radius.circular(6),
    );
    canvas.drawRRect(card2, lightFill);
    canvas.drawRRect(card2, strokePaint..strokeWidth = 1.2);
    // circle inside card2
    canvas.drawCircle(Offset(size.width * 0.30, 101), 6, Paint()..color = isDark ? const Color(0xFF3E3E3A) : const Color(0xFFD6D6D2));

    // Bottom toggle card (skeleton)
    final card3 = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.26, 124, size.width * 0.34, 26),
      const Radius.circular(6),
    );
    canvas.drawRRect(card3, lightFill);
    canvas.drawRRect(card3, strokePaint..strokeWidth = 1.2);
    canvas.drawCircle(Offset(size.width * 0.30, 137), 6, Paint()..color = isDark ? const Color(0xFF3E3E3A) : const Color(0xFFD6D6D2));

    // 2. Potted plant on bottom-left
    // Pot
    final potPath = Path()
      ..moveTo(size.width * 0.12, 168)
      ..lineTo(size.width * 0.14, 150)
      ..lineTo(size.width * 0.22, 150)
      ..lineTo(size.width * 0.24, 168)
      ..close();
    canvas.drawPath(potPath, strokePaint..strokeWidth = 1.8);
    // Plant leaves
    canvas.drawOval(
      Rect.fromCenter(center: Offset(size.width * 0.18, 142), width: 12, height: 18),
      greenPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(size.width * 0.14, 146), width: 14, height: 10),
      greenPaint,
    );

    // 3. Stylized character on the right pointing finger at the switch
    final charX = size.width * 0.74;

    // Head
    canvas.drawCircle(Offset(charX, 36), 11, Paint()..color = const Color(0xFFFCD34D));
    // Hair/beard
    final hairPaint = Paint()..color = isDark ? Colors.white : const Color(0xFF1E293B);
    canvas.drawArc(
      Rect.fromCircle(center: Offset(charX - 1, 35), radius: 11),
      3.14 * 0.8,
      3.14 * 1.0,
      true,
      hairPaint,
    );

    // Yellow shirt (torso)
    final torsoPath = Path()
      ..moveTo(charX - 13, 50)
      ..lineTo(charX + 13, 50)
      ..lineTo(charX + 16, 110)
      ..lineTo(charX - 16, 110)
      ..close();
    canvas.drawPath(torsoPath, yellowPaint);
    canvas.drawPath(torsoPath, strokePaint..strokeWidth = 1.8);

    // Arm reaching to toggle switch
    final armPath = Path()
      ..moveTo(charX - 10, 56)
      ..lineTo(size.width * 0.60, 54)
      ..lineTo(size.width * 0.58, 48); // index finger pointing at switch knob
    canvas.drawPath(armPath, strokePaint..strokeWidth = 2.2);

    // Blue pants (lower body)
    final pantsPath = Path()
      ..moveTo(charX - 16, 110)
      ..lineTo(charX + 16, 110)
      ..lineTo(charX + 13, 168)
      ..lineTo(charX - 13, 168)
      ..close();
    canvas.drawPath(pantsPath, bluePaint);
    canvas.drawPath(pantsPath, strokePaint..strokeWidth = 1.8);

    // Ground line
    canvas.drawLine(
      Offset(size.width * 0.08, 168),
      Offset(size.width * 0.88, 168),
      strokePaint..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _PreparationsGraphicPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
