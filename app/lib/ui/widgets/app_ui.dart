import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/device_info.dart';

/// Direction-aware "forward" chevron (points toward the reading direction).
///
/// The icons are passed to [Icon] as constant [IconData] so Flutter's icon
/// tree-shaker keeps their glyphs in release builds.
class AppChevron extends StatelessWidget {
  final double size;
  final Color? color;

  const AppChevron({super.key, this.size = 20, this.color});

  @override
  Widget build(BuildContext context) {
    if (Directionality.of(context) == TextDirection.rtl) {
      return Icon(Icons.chevron_left_rounded, size: size, color: color);
    }
    return Icon(Icons.chevron_right_rounded, size: size, color: color);
  }
}

/// Direction-aware "back" icon (points right in RTL, left in LTR).
class AppBackIcon extends StatelessWidget {
  final double size;
  final Color? color;

  const AppBackIcon({super.key, this.size = 20, this.color});

  @override
  Widget build(BuildContext context) {
    if (Directionality.of(context) == TextDirection.rtl) {
      return Icon(Icons.arrow_forward_ios_rounded, size: size, color: color);
    }
    return Icon(Icons.arrow_back_ios_new_rounded, size: size, color: color);
  }
}

/// Direction-aware "forward" arrow (points left in RTL, right in LTR).
class AppForwardArrow extends StatelessWidget {
  final double size;
  final Color? color;

  const AppForwardArrow({super.key, this.size = 16, this.color});

  @override
  Widget build(BuildContext context) {
    if (Directionality.of(context) == TextDirection.rtl) {
      return Icon(Icons.arrow_back_rounded, size: size, color: color);
    }
    return Icon(Icons.arrow_forward_rounded, size: size, color: color);
  }
}

/// Large page title used at the top of tab screens.
class AppHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const AppHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(24, 24, 24, 16),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.headlineMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// A flat neutral card with the design-system border and radius.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final bool clip;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppTheme.radiusCard,
    this.clip = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (isDark ? AppTheme.darkCard : AppTheme.cardLight),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? (isDark ? AppTheme.darkBorder : AppTheme.borderLight),
        ),
      ),
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: child,
    );

    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: card,
      ),
    );
  }
}

/// Small muted section label ("قريب منك").
class AppSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const AppSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (trailing == null)
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            )
          else ...[
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: trailing!,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Numeric/unit text ("12.4 MB/s", "0 B", "4.2 MB / 182 MB").
///
/// Forces LTR so unit-only strings are not re-ordered inside Arabic (RTL)
/// layouts, where "0 B" would otherwise be rendered as "B 0".
class UnitText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const UnitText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    // Keep the platform text direction for alignment, but resolve glyphs LTR.
    final ambient = Directionality.of(context);
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign ??
          (ambient == TextDirection.rtl ? TextAlign.right : TextAlign.left),
      textDirection: TextDirection.ltr,
    );
  }
}

/// Letter/icon avatar used in device and history lists.
class LeadingAvatar extends StatelessWidget {
  final String? letter;
  final IconData? icon;

  /// Optional explicit child (usually a [Text] or [Icon]). Prefer this when the
  /// glyph matters: icons passed through a field are removed by Flutter's
  /// icon tree-shaker in release builds.
  final Widget? child;
  final double size;
  final Color? background;
  final Color? foreground;

  const LeadingAvatar({
    super.key,
    this.letter,
    this.icon,
    this.child,
    this.size = 42,
    this.background,
    this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final fg = foreground ?? AppTheme.textPrimaryOf(context);
    final Widget? content = child ??
        (letter != null
            ? Text(
                letter!,
                style: TextStyle(
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              )
            : (icon != null ? Icon(icon, size: size * 0.46, color: fg) : null));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? AppTheme.surfaceVariantOf(context),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: content,
    );
  }
}

/// A simple empty state with an icon, title and optional action.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariantOf(context),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 32,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Persistent bottom navigation shared by Home / History / Settings.
class AppBottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;

  const AppBottomNav({
    super.key,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);

    final items = <_NavItem>[
      _NavItem(
        label: strings.homeTab,
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
      ),
      _NavItem(
        label: strings.history,
        icon: Icons.history_rounded,
        activeIcon: Icons.history_rounded,
      ),
      _NavItem(
        label: strings.settings,
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings_rounded,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceOf(context),
        border: Border(
          top: BorderSide(
            color: AppTheme.borderOf(context),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          // The tab bar keeps its 76 dp rhythm but the items stay inside the
          // same centred column as the pages on wide desktop windows.
          padding: const EdgeInsets.only(bottom: 12),
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _BottomNavButton(
                          item: items[i],
                          selected: index == i,
                          onTap: () => onChanged(i),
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
  }
}

/// One hairline-separated row inside an [AppCard].
///
/// Mirrors the design's `.r` row: 14/16 padding, 12 gap, 16 px title with an
/// optional 13 px muted second line, an optional trailing value and a chevron.
/// The hairline sits under every row except the last one in the card.
class AppRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Color? trailingColor;
  final Widget? trailing;
  final bool showChevron;
  final bool last;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const AppRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailingColor,
    this.trailing,
    this.showChevron = true,
    this.last = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppTheme.darkMuted : AppTheme.mutedLight;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    color: isDark ? AppTheme.darkText : AppTheme.textLight,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else if (trailingText != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.42,
                ),
                child: Text(
                  trailingText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: trailingColor ?? muted),
                ),
              ),
            ),
          ],
          if (showChevron && trailing == null) ...[
            const SizedBox(width: 6),
            AppChevron(size: 16, color: muted),
          ],
        ],
      ),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(
                    bottom: BorderSide(
                      color: isDark ? AppTheme.darkDivider : AppTheme.dividerLight,
                    ),
                  ),
          ),
          child: content,
        ),
      ),
    );
  }
}

/// The design's 40 dp circular letter avatar.
class AppAvatar extends StatelessWidget {
  final String? letter;
  final Widget? child;

  const AppAvatar({super.key, this.letter, this.child});

  @override
  Widget build(BuildContext context) {
    return LeadingAvatar(letter: letter, size: 40, child: child);
  }
}

/// Crisp vector Phone / Computer icon matching the 24x24 SVG glyphs.
class DeviceSvgIcon extends StatelessWidget {
  final DeviceType deviceType;
  final double size;
  final Color? color;

  const DeviceSvgIcon({
    super.key,
    required this.deviceType,
    this.size = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedColor =
        color ?? (isDark ? AppTheme.darkText : AppTheme.textLight);
    final isMobile =
        deviceType == DeviceType.phone || deviceType == DeviceType.tablet;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DeviceSvgPainter(
          isMobile: isMobile,
          color: resolvedColor,
        ),
      ),
    );
  }
}

class _DeviceSvgPainter extends CustomPainter {
  final bool isMobile;
  final Color color;

  const _DeviceSvgPainter({
    required this.isMobile,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final scale = sx < sy ? sx : sy;
    final dx = (size.width - 24.0 * scale) / 2.0;
    final dy = (size.height - 24.0 * scale) / 2.0;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    Rect r(double x, double y, double w, double h) =>
        Rect.fromLTWH(dx + x * scale, dy + y * scale, w * scale, h * scale);
    Offset p(double x, double y) => Offset(dx + x * scale, dy + y * scale);

    if (isMobile) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          r(6, 2.5, 12, 19),
          Radius.circular(2.5 * scale),
        ),
        paint,
      );
      canvas.drawLine(p(10, 18.5), p(14, 18.5), paint);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          r(3, 4, 18, 12.5),
          Radius.circular(2.5 * scale),
        ),
        paint,
      );
      canvas.drawLine(p(12, 16.5), p(12, 20), paint);
      canvas.drawLine(p(8, 20), p(16, 20), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DeviceSvgPainter oldDelegate) =>
      oldDelegate.isMobile != isMobile || oldDelegate.color != color;
}

/// Shared PIN block: 56x64 boxes, radius 14, page-coloured fill.
class PinCodeBoxes extends StatelessWidget {
  final String code;
  final bool isDark;

  const PinCodeBoxes({super.key, required this.code, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final cleaned = code.replaceAll(' ', '').trim();
    final digits = cleaned.isEmpty ? <String>[] : cleaned.split('');
    final shown =
        digits.length > 6 ? digits.sublist(digits.length - 6) : digits;
    if (shown.isEmpty) return const SizedBox.shrink();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Container(
                width: 56,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceVariantOf(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.borderOf(context),
                  ),
                ),
                child: Text(
                  shown[i],
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    color: AppTheme.textPrimaryOf(context),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Large action tile used by Home: a filled or outlined block with one bold
/// label. Height and type scale come from the design (150/96, 28/22).
class AppActionTile extends StatelessWidget {
  final String label;
  final bool filled;
  final double height;
  final double fontSize;
  final VoidCallback onTap;
  final IconData? icon;
  final String? iconAsset;

  const AppActionTile({
    super.key,
    required this.label,
    required this.filled,
    required this.height,
    required this.fontSize,
    required this.onTap,
    this.icon,
    this.iconAsset,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radiusLarge);
    final background = filled
        ? AppTheme.primaryOf(context)
        : AppTheme.surfaceOf(context);
    final foreground = filled
        ? AppTheme.onPrimaryOf(context)
        : AppTheme.textPrimaryOf(context);

    return Material(
      color: background,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: height,
          width: double.infinity,
          alignment: (icon != null || iconAsset != null)
              ? null
              : AlignmentDirectional.centerStart,
          padding: (icon != null || iconAsset != null)
              ? const EdgeInsets.symmetric(horizontal: 24, vertical: 20)
              : const EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: filled
                ? null
                : Border.all(
                    color: AppTheme.borderOf(context),
                  ),
          ),
          child: (icon != null || iconAsset != null)
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (iconAsset != null)
                      (iconAsset!.toLowerCase().endsWith('.svg')
                          ? SvgPicture.asset(
                              iconAsset!,
                              width: 34,
                              height: 34,
                              colorFilter: ColorFilter.mode(
                                foreground,
                                BlendMode.srcIn,
                              ),
                            )
                          : Image.asset(
                              iconAsset!,
                              width: 34,
                              height: 34,
                              color: foreground,
                            ))
                    else
                      Icon(icon, size: 34, color: foreground),
                    const SizedBox(height: 14),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: FontWeight.w700,
                            color: foreground,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                      height: 1.25,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;

  _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class _BottomNavButton extends StatelessWidget {
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _BottomNavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? AppTheme.primaryOf(context)
        : AppTheme.textSecondaryOf(context);
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(selected ? item.activeIcon : item.icon, size: 22, color: color),
          const SizedBox(height: 4),
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.25,
              color: color,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
