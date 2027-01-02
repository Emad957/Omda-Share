import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/logger.dart';
import '../widgets/app_ui.dart';

/// Public, open-source support links for OmdaShare Desktop.
class _SupportLinks {
  static const String airtmUrl = 'https://airtm.me/emad4m5uu0hy';
  static const String instaPayUrl =
      'https://ipn.eg/S/emadkamel007/instapay/662wXv';
}

enum _FlagKind {
  egypt,
  saudiArabia,
  uae,
  kuwait,
  qatar,
  jordan,
  morocco,
  usa,
  uk,
  germany,
  france,
  spain,
  pakistan,
  canada,
  globe,
}

class _CountryOption {
  final String code;
  final String nameEn;
  final String nameAr;
  final _FlagKind flag;

  const _CountryOption({
    required this.code,
    required this.nameEn,
    required this.nameAr,
    required this.flag,
  });

  bool get isEgypt => code == 'EG';

  String labelFor(AppStrings strings) => strings.isArabic ? nameAr : nameEn;
}

const List<_CountryOption> _kCountries = [
  _CountryOption(
    code: 'EG',
    nameEn: 'Egypt',
    nameAr: 'مصر',
    flag: _FlagKind.egypt,
  ),
  _CountryOption(
    code: 'SA',
    nameEn: 'Saudi Arabia',
    nameAr: 'السعودية',
    flag: _FlagKind.saudiArabia,
  ),
  _CountryOption(
    code: 'AE',
    nameEn: 'United Arab Emirates',
    nameAr: 'الإمارات',
    flag: _FlagKind.uae,
  ),
  _CountryOption(
    code: 'KW',
    nameEn: 'Kuwait',
    nameAr: 'الكويت',
    flag: _FlagKind.kuwait,
  ),
  _CountryOption(
    code: 'QA',
    nameEn: 'Qatar',
    nameAr: 'قطر',
    flag: _FlagKind.qatar,
  ),
  _CountryOption(
    code: 'JO',
    nameEn: 'Jordan',
    nameAr: 'الأردن',
    flag: _FlagKind.jordan,
  ),
  _CountryOption(
    code: 'MA',
    nameEn: 'Morocco',
    nameAr: 'المغرب',
    flag: _FlagKind.morocco,
  ),
  _CountryOption(
    code: 'US',
    nameEn: 'United States',
    nameAr: 'الولايات المتحدة',
    flag: _FlagKind.usa,
  ),
  _CountryOption(
    code: 'GB',
    nameEn: 'United Kingdom',
    nameAr: 'المملكة المتحدة',
    flag: _FlagKind.uk,
  ),
  _CountryOption(
    code: 'DE',
    nameEn: 'Germany',
    nameAr: 'ألمانيا',
    flag: _FlagKind.germany,
  ),
  _CountryOption(
    code: 'FR',
    nameEn: 'France',
    nameAr: 'فرنسا',
    flag: _FlagKind.france,
  ),
  _CountryOption(
    code: 'ES',
    nameEn: 'Spain',
    nameAr: 'إسبانيا',
    flag: _FlagKind.spain,
  ),
  _CountryOption(
    code: 'PK',
    nameEn: 'Pakistan',
    nameAr: 'باكستان',
    flag: _FlagKind.pakistan,
  ),
  _CountryOption(
    code: 'CA',
    nameEn: 'Canada',
    nameAr: 'كندا',
    flag: _FlagKind.canada,
  ),
  _CountryOption(
    code: 'GLOBAL',
    nameEn: 'International / Other',
    nameAr: 'دولي / دولة أخرى',
    flag: _FlagKind.globe,
  ),
];

/// Open-source Desktop Support screen featuring:
/// - 100% offline country auto-detection (no network requests, no tracking)
/// - Crisp vector flags (renders cleanly on Windows, Linux & macOS where
///   emoji flags fall back to plain letters)
/// - Manual country selector so VPN/proxy users can switch with one click
/// - InstaPay for Egypt and Airtm globally, each with QR code + browser launch
class DesktopSupportScreen extends StatefulWidget {
  const DesktopSupportScreen({super.key});

  @override
  State<DesktopSupportScreen> createState() => _DesktopSupportScreenState();
}

class _DesktopSupportScreenState extends State<DesktopSupportScreen> {
  late _CountryOption _selected;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _selected = _detectInitialCountry();
  }

  /// Detects the user's region strictly offline from OS locale & timezone.
  _CountryOption _detectInitialCountry() {
    try {
      final localeUpper = Platform.localeName.toUpperCase();
      final tzLower = DateTime.now().timeZoneName.toLowerCase();

      if (localeUpper.contains('_EG') ||
          localeUpper.contains('-EG') ||
          tzLower.contains('egypt') ||
          tzLower.contains('cairo')) {
        return _kCountries.first; // Egypt
      }

      for (final c in _kCountries) {
        if (c.code == 'GLOBAL') continue;
        if (localeUpper.contains('_${c.code}') ||
            localeUpper.contains('-${c.code}')) {
          return c;
        }
      }
    } catch (_) {}

    return _kCountries.last; // International / Other
  }

  Future<void> _openUrl(String url, AppStrings strings) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return;
    if (_opening) return;

    setState(() => _opening = true);
    var ok = false;
    try {
      if (Platform.isWindows) {
        final res = await Process.run(
          'rundll32.exe',
          ['url.dll,FileProtocolHandler', url],
        );
        ok = res.exitCode == 0;
      } else if (Platform.isMacOS) {
        final res = await Process.run('open', [url]);
        ok = res.exitCode == 0;
      } else if (Platform.isLinux) {
        final res = await Process.run('xdg-open', [url]);
        ok = res.exitCode == 0;
      }
    } catch (e, st) {
      AppLogger.warning('Could not open support URL: $e\n$st');
      ok = false;
    }

    if (!mounted) return;
    setState(() => _opening = false);

    if (!ok) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.supportLinkCopied)),
      );
    }
  }

  Future<void> _copyUrl(String url, AppStrings strings) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(strings.supportLinkCopied)),
    );
  }

  Future<void> _showCountryPicker(AppStrings strings) async {
    final picked = await showDialog<_CountryOption>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380, maxHeight: 500),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.supportSelectCountry,
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppTheme.borderOf(ctx)),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: _kCountries.length,
                    itemBuilder: (ctx, index) {
                      final option = _kCountries[index];
                      final selected = option.code == _selected.code;
                      final primary = AppTheme.primaryOf(ctx);
                      return InkWell(
                        onTap: () => Navigator.of(ctx).pop(option),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              _CountryFlag(kind: option.flag),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  option.labelFor(strings),
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? primary
                                        : AppTheme.textPrimaryOf(ctx),
                                  ),
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: primary,
                                ),
                            ],
                          ),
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

    if (picked != null && mounted) {
      setState(() => _selected = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final primary = AppTheme.primaryOf(context);
    final container = AppTheme.primaryContainerOf(context);
    final isEgypt = _selected.isEgypt;

    final activeUrl = isEgypt ? _SupportLinks.instaPayUrl : _SupportLinks.airtmUrl;
    final activeTitle = isEgypt ? 'InstaPay' : 'Airtm';
    final activeDesc = isEgypt
        ? strings.supportInstaPayDesc
        : strings.supportAirtmDesc;
    final openLabel = isEgypt
        ? strings.supportOpenInstaPay
        : strings.supportOpenAirtm;
    final switchLabel = isEgypt
        ? strings.supportSwitchToAirtm
        : strings.supportSwitchToInstaPay;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const AppBackIcon(),
        ),
        title: Text(strings.supportScreenTitle),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: [
                // Calm hero header
                AppCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: container,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.volunteer_activism_rounded,
                          size: 26,
                          color: primary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        strings.supportHeadline,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        strings.supportBody,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppTheme.textSecondaryOf(context),
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Country / Region selector with crisp vector flags
                AppCard(
                  onTap: () => _showCountryPicker(strings),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      _CountryFlag(kind: _selected.flag),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _selected.labelFor(strings),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Active payment method card (auto-switched by region)
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: AppCard(
                    key: ValueKey(isEgypt ? 'instapay' : 'airtm'),
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: container.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            activeTitle,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          activeDesc,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.textSecondaryOf(context),
                            height: 1.45,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.borderOf(context),
                            ),
                          ),
                          child: QrImageView(
                            data: activeUrl,
                            version: QrVersions.auto,
                            size: 164,
                            eyeStyle: const QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: Color(0xFF1A1A1A),
                            ),
                            dataModuleStyle: const QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: Color(0xFF1A1A1A),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          strings.supportScanHint,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondaryOf(context),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _opening
                                    ? null
                                    : () => _openUrl(activeUrl, strings),
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  openLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: () => _copyUrl(activeUrl, strings),
                              icon: const Icon(Icons.copy_rounded, size: 17),
                              label: Text(strings.copy),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Subtle 1-click toggle to the alternate method
                Center(
                  child: TextButton(
                    onPressed: () {
                      setState(() {
                        _selected = isEgypt
                            ? _kCountries.last // International (Airtm)
                            : _kCountries.first; // Egypt (InstaPay)
                      });
                    },
                    child: Text(
                      switchLabel,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp vector rounded-rectangle country flag that renders identically on
/// Windows, Linux, and macOS (never falls back to letter boxes like emojis).
class _CountryFlag extends StatelessWidget {
  final _FlagKind kind;

  const _CountryFlag({required this.kind});

  @override
  Widget build(BuildContext context) {
    if (kind == _FlagKind.globe) {
      return Container(
        width: 28,
        height: 20,
        decoration: BoxDecoration(
          color: AppTheme.primaryContainerOf(context),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: AppTheme.primaryOf(context).withValues(alpha: 0.25),
            width: 0.7,
          ),
        ),
        child: Icon(
          Icons.public_rounded,
          size: 14,
          color: AppTheme.primaryOf(context),
        ),
      );
    }

    return Container(
      width: 28,
      height: 20,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Colors.black.withValues(alpha: 0.14),
          width: 0.7,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(painter: _FlagPainter(kind)),
    );
  }
}

class _FlagPainter extends CustomPainter {
  final _FlagKind kind;

  const _FlagPainter(this.kind);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Paint()..style = PaintingStyle.fill;

    void hStripe(int index, int count, Color color) {
      p.color = color;
      canvas.drawRect(
        Rect.fromLTWH(0, h * index / count, w, h / count + 0.5),
        p,
      );
    }

    void vStripe(int index, int count, Color color) {
      p.color = color;
      canvas.drawRect(
        Rect.fromLTWH(w * index / count, 0, w / count + 0.5, h),
        p,
      );
    }

    switch (kind) {
      case _FlagKind.egypt:
        hStripe(0, 3, const Color(0xFFCE1126));
        hStripe(1, 3, Colors.white);
        hStripe(2, 3, const Color(0xFF111111));
        p.color = const Color(0xFFC09300);
        canvas.drawCircle(Offset(w / 2, h / 2), 2.1, p);
      case _FlagKind.saudiArabia:
        p.color = const Color(0xFF006C35);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = Colors.white;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.25, h * 0.36, w * 0.5, h * 0.12),
            const Radius.circular(1),
          ),
          p,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.28, h * 0.58, w * 0.44, h * 0.08),
            const Radius.circular(1),
          ),
          p,
        );
      case _FlagKind.uae:
        hStripe(0, 3, const Color(0xFF00732F));
        hStripe(1, 3, Colors.white);
        hStripe(2, 3, const Color(0xFF111111));
        p.color = const Color(0xFFFF0000);
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.26, h), p);
      case _FlagKind.kuwait:
        hStripe(0, 3, const Color(0xFF007A3D));
        hStripe(1, 3, Colors.white);
        hStripe(2, 3, const Color(0xFFCE1126));
        p.color = const Color(0xFF111111);
        final trap = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.28, h / 3)
          ..lineTo(w * 0.28, h * 2 / 3)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(trap, p);
      case _FlagKind.qatar:
        p.color = const Color(0xFF8D1B3D);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = Colors.white;
        final path = Path()..moveTo(0, 0)..lineTo(w * 0.28, 0);
        const teeth = 7;
        for (var i = 0; i < teeth; i++) {
          final y1 = h * (i + 0.5) / teeth;
          final y2 = h * (i + 1) / teeth;
          path.lineTo(w * 0.36, y1);
          path.lineTo(w * 0.28, y2);
        }
        path.lineTo(0, h);
        path.close();
        canvas.drawPath(path, p);
      case _FlagKind.jordan:
        hStripe(0, 3, const Color(0xFF111111));
        hStripe(1, 3, Colors.white);
        hStripe(2, 3, const Color(0xFF007A3D));
        p.color = const Color(0xFFCE1126);
        final tri = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.42, h / 2)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(tri, p);
        p.color = Colors.white;
        canvas.drawCircle(Offset(w * 0.14, h / 2), 1.5, p);
      case _FlagKind.morocco:
        p.color = const Color(0xFFC1272D);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p
          ..color = const Color(0xFF006233)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        final cx = w / 2;
        final cy = h / 2;
        const r = 4.6;
        final star = Path();
        for (var i = 0; i < 6; i++) {
          final idx = (i * 2) % 5;
          final angle = -1.5707963 + idx * 1.256637;
          final pt = Offset(cx + r * _cos(angle), cy + r * _sin(angle));
          if (i == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        canvas.drawPath(star, p);
      case _FlagKind.usa:
        for (var i = 0; i < 7; i++) {
          hStripe(i, 7, i.isEven ? const Color(0xFFB22234) : Colors.white);
        }
        p.color = const Color(0xFF3C3B6E);
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.44, h * 4 / 7), p);
        p.color = Colors.white;
        for (var r = 0; r < 2; r++) {
          for (var c = 0; c < 3; c++) {
            canvas.drawCircle(
              Offset(w * (0.09 + c * 0.12), h * (0.16 + r * 0.24)),
              0.9,
              p,
            );
          }
        }
      case _FlagKind.uk:
        p.color = const Color(0xFF012169);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p
          ..color = Colors.white
          ..strokeWidth = 3.2
          ..style = PaintingStyle.stroke;
        canvas.drawLine(Offset.zero, Offset(w, h), p);
        canvas.drawLine(Offset(w, 0), Offset(0, h), p);
        p
          ..color = const Color(0xFFC8102E)
          ..strokeWidth = 1.4;
        canvas.drawLine(Offset.zero, Offset(w, h), p);
        canvas.drawLine(Offset(w, 0), Offset(0, h), p);
        p.style = PaintingStyle.fill;
        p.color = Colors.white;
        canvas.drawRect(Rect.fromLTWH(w * 0.39, 0, w * 0.22, h), p);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.35, w, h * 0.3), p);
        p.color = const Color(0xFFC8102E);
        canvas.drawRect(Rect.fromLTWH(w * 0.44, 0, w * 0.12, h), p);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.41, w, h * 0.18), p);
      case _FlagKind.germany:
        hStripe(0, 3, const Color(0xFF111111));
        hStripe(1, 3, const Color(0xFFDD0000));
        hStripe(2, 3, const Color(0xFFFFCE00));
      case _FlagKind.france:
        vStripe(0, 3, const Color(0xFF0055A4));
        vStripe(1, 3, Colors.white);
        vStripe(2, 3, const Color(0xFFEF4135));
      case _FlagKind.spain:
        hStripe(0, 4, const Color(0xFFAA151B));
        p.color = const Color(0xFFF1BF00);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.25, w, h * 0.5), p);
        hStripe(3, 4, const Color(0xFFAA151B));
      case _FlagKind.pakistan:
        p.color = const Color(0xFF01411C);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = Colors.white;
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.25, h), p);
        canvas.drawCircle(Offset(w * 0.62, h / 2), 4.2, p);
        p.color = const Color(0xFF01411C);
        canvas.drawCircle(Offset(w * 0.68, h * 0.44), 3.7, p);
      case _FlagKind.canada:
        p.color = Colors.white;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = const Color(0xFFFF0000);
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.24, h), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.76, 0, w * 0.24, h), p);
        canvas.drawCircle(Offset(w / 2, h / 2), 3.2, p);
      case _FlagKind.globe:
        break;
    }
  }

  // Tiny inline trig helpers avoid importing dart:math just for Morocco's star.
  static double _cos(double a) {
    final x = _norm(a);
    final x2 = x * x;
    return 1 - x2 / 2 + x2 * x2 / 24 - x2 * x2 * x2 / 720;
  }

  static double _sin(double a) => _cos(a - 1.5707963);

  static double _norm(double a) {
    var v = a;
    while (v > 3.14159265) {
      v -= 6.2831853;
    }
    while (v < -3.14159265) {
      v += 6.2831853;
    }
    return v;
  }

  @override
  bool shouldRepaint(covariant _FlagPainter oldDelegate) =>
      oldDelegate.kind != kind;
}
