import 'package:flutter/material.dart';

/// Shared phone/desktop layout metrics.
///
/// The design is tuned for a ~390 dp phone but must also breathe on the
/// desktop window, so screens ask this helper instead of hard-coding 24 px
/// paddings and fixed heights.
class AppLayout {
  /// Widest content column used by every screen (keeps desktop readable).
  static const double maxContentWidth = 600;

  /// True on phones and other narrow windows (< 480 dp wide).
  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 480;

  /// Foldable cover screens and other very narrow phones (< 360 dp).
  static bool isTiny(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 360;

  /// Horizontal page padding: 16 dp on phones, 24 dp on desktop.
  static double sidePadding(BuildContext context) =>
      isCompact(context) ? 16 : 24;

  static EdgeInsets pagePadding(
    BuildContext context, {
    double top = 20,
    double bottom = 28,
  }) {
    final h = sidePadding(context);
    return EdgeInsets.fromLTRB(h, top, h, bottom);
  }

  /// Paddings for the sticky bottom action bars.
  static EdgeInsets bottomBarPadding(BuildContext context) =>
      EdgeInsets.fromLTRB(
        sidePadding(context),
        12,
        sidePadding(context),
        16,
      );

  /// Large hero numbers ("72%") shrink a little on small phones.
  static double heroNumberSize(BuildContext context) =>
      isCompact(context) ? 60 : 72;

  /// Radar diameter for the discovery screen.
  static double radarSize(BuildContext context) =>
      isTiny(context) ? 190 : (isCompact(context) ? 220 : 250);

  /// Column count for the file-picker grid.
  static int pickerColumns(BuildContext context) =>
      isTiny(context) ? 2 : 3;
}
