import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../domain/entities/skill/skill_progress.dart';
import '../kashi/khatam.dart';

/// One star per session a class asks for; the done ones are gold.
class SessionStreak extends StatelessWidget {
  const SessionStreak({super.key, required this.done, required this.asked});

  final int done;
  final int asked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return ExcludeSemantics(
      child: Wrap(spacing: 5, runSpacing: 5, children: [
        for (var i = 0; i < asked; i++)
          SizedBox.square(
            key: ValueKey('streak-${i < done ? 'done' : 'open'}-$i'),
            dimension: 20,
            child: ClipPath(
              clipper: const KhatamClipper(),
              child: ColoredBox(color: i < done ? colors.reward : colors.line),
            ),
          ),
      ]),
    );
  }
}

/// One bar per hurdle of a skill, the easiest first: full once passed, and
/// the next one filling up on the way to it.
class HurdleBars extends StatelessWidget {
  const HurdleBars(
      {super.key, required this.progress, required this.hasTrained});

  final SkillProgress progress;

  /// At least one session was done: then the next bar is never empty, so the
  /// effort shows even before a hurdle is passed.
  final bool hasTrained;

  static const firstBit = .15;

  double _fill(int index) {
    if (index < progress.standardsDone) return 1;
    if (index > progress.standardsDone || !hasTrained) return 0;
    return math.max(firstBit, progress.towardsNext);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return ExcludeSemantics(
      child: Row(children: [
        for (var i = 0; i < progress.standardsTotal; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 10,
              color: colors.line,
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: _fill(i),
                heightFactor: 1,
                child: ColoredBox(
                    color: i < progress.standardsDone
                        ? colors.reward
                        : colors.tile),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
