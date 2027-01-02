import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Brand header displaying "Omda" at the start edge and the OmdaShare vector
/// logo pinned to the opposite screen edge (works cleanly in LTR and RTL).
class OmdaBrandTitle extends StatelessWidget {
  final TextStyle? style;

  const OmdaBrandTitle({super.key, this.style});

  @override
  Widget build(BuildContext context) {
    const logoSize = 30.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text('Omda', style: style),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SvgPicture.asset(
            'assets/images/app_icon.svg',
            width: logoSize,
            height: logoSize,
          ),
        ),
      ],
    );
  }
}
