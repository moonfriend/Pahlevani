import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_typography.dart';

/// A square − or + beside a count; null [onTap] greys it out.
class KashiStepperButton extends StatelessWidget {
  const KashiStepperButton(
      {super.key,
      required this.glyph,
      required this.tooltip,
      required this.onTap,
      this.size = 60});

  final String glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.inset,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: Text(glyph,
                  style: KashiTextStyles.ui.copyWith(
                      fontSize: size / 2,
                      color: onTap == null
                          ? colors.textMuted
                          : colors.textPrimary)),
            ),
          ),
        ),
      ),
    );
  }
}
