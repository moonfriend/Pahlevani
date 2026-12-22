import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_palette.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/progression/ladder_progress.dart';

/// "On your way to: full push-up", a stack that fills up standard by
/// standard, and how many sessions remain to the next one.
///
/// A simple first version; the designed graphic replaces it later. A lajvard
/// scene in both themes, so it fits the Complete screen and the preview.
class LadderProgressCard extends StatelessWidget {
  const LadderProgressCard({super.key, required this.progress});

  final LadderProgress progress;

  String get _next => switch (progress) {
        LadderProgress(goalReached: true) => 'You reached your goal.',
        LadderProgress(sessionsToNextStandard: 1) =>
          '1 more session to the next standard',
        LadderProgress(:final sessionsToNextStandard) =>
          '$sessionsToNextStandard more sessions to the next standard',
      };

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: KashiPalette.lajvard500,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Semantics(
            label: '${progress.standardsDone} of ${progress.standardsTotal} '
                'standards done',
            child: _Stack(
                done: progress.standardsDone, total: progress.standardsTotal),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('On your way to',
                    style: KashiTextStyles.ui
                        .copyWith(fontSize: 12, color: KashiPalette.sky300)),
                Text(progress.goal,
                    style: KashiTextStyles.heading
                        .copyWith(fontSize: 20, color: Colors.white)),
                const SizedBox(height: 4),
                Text(_next,
                    style: KashiTextStyles.ui
                        .copyWith(fontSize: 13, color: KashiPalette.aqua300)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// One brick per standard, the lowest first.
class _Stack extends StatelessWidget {
  const _Stack({required this.done, required this.total});

  final int done;
  final int total;

  static const double _height = 72;
  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: _height,
      child: Column(children: [
        for (var i = total - 1; i >= 0; i--)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: i == 0 ? 0 : _gap),
              child: SizedBox.expand(
                child: ColoredBox(
                    color: i < done
                        ? KashiPalette.yellow400
                        : KashiPalette.lajvard700),
              ),
            ),
          ),
      ]),
    );
  }
}
