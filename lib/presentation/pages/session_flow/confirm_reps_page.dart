import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/progression/ladder_set.dart';
import '../../widgets/kashi/kashi_action_button.dart';
import '../../widgets/kashi/kashi_stepper_button.dart';

/// The end of a ladder session: every set with the reps the audio got to,
/// to confirm or correct in one go. The next session is worked out from
/// these numbers, so leaving without Save changes nothing.
///
/// No comparison with last time, by design.
class ConfirmRepsPage extends StatefulWidget {
  const ConfirmRepsPage(
      {super.key,
      required this.sets,
      required this.onSave,
      required this.onSkip});

  final List<LadderSet> sets;

  /// The confirmed reps, one per set.
  final ValueChanged<List<int>> onSave;
  final VoidCallback onSkip;

  @override
  State<ConfirmRepsPage> createState() => _ConfirmRepsPageState();
}

class _ConfirmRepsPageState extends State<ConfirmRepsPage> {
  late final List<int> _reps = [for (final s in widget.sets) s.reached];

  static const double _maxContentWidth = 560;

  void _change(int set, int by) => setState(() => _reps[set] += by);

  /// "Wall push-up · set 2": sets are counted per ladder.
  String _name(int i) {
    final set = widget.sets[i];
    final number = widget.sets
        .take(i + 1)
        .where((s) => s.progressionId == set.progressionId)
        .length;
    return '${set.exerciseName} · set $number';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Scaffold(
      backgroundColor: colors.ground,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 12),
                    children: [
                      Text('How many did you do?',
                          style: KashiTextStyles.heading.copyWith(
                              fontSize: 30,
                              height: 1.15,
                              color: colors.textPrimary)),
                      const SizedBox(height: 8),
                      Text('Your next session follows from these numbers.',
                          style: KashiTextStyles.body
                              .copyWith(fontSize: 14, color: colors.textBody)),
                      const SizedBox(height: 18),
                      for (var i = 0; i < widget.sets.length; i++)
                        _SetRow(
                          key: ValueKey('confirm-set-$i'),
                          name: _name(i),
                          target: widget.sets[i].target,
                          reps: _reps[i],
                          onFewer: _reps[i] > 0 ? () => _change(i, -1) : null,
                          onMore: () => _change(i, 1),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KashiActionButton(
                          label: 'Save',
                          onPressed: () =>
                              widget.onSave(List.unmodifiable(_reps))),
                      TextButton(
                        onPressed: widget.onSkip,
                        style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            foregroundColor: colors.textMuted,
                            shape: const RoundedRectangleBorder()),
                        child: Text('Skip logging',
                            style: KashiTextStyles.ui
                                .copyWith(color: colors.textMuted)),
                      ),
                    ],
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

class _SetRow extends StatelessWidget {
  const _SetRow({
    super.key,
    required this.name,
    required this.target,
    required this.reps,
    required this.onFewer,
    required this.onMore,
  });

  final String name;
  final int target;
  final int reps;
  final VoidCallback? onFewer;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: colors.line))),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: KashiTextStyles.ui.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
              Text('Target: $target',
                  style: KashiTextStyles.ui
                      .copyWith(fontSize: 12.5, color: colors.textMuted)),
            ],
          ),
        ),
        // − count + reads left to right in Farsi too.
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            KashiStepperButton(
                glyph: '−', tooltip: 'Fewer', onTap: onFewer, size: 48),
            SizedBox(
              width: 56,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$reps',
                    style: KashiTextStyles.number
                        .copyWith(fontSize: 28, color: colors.textPrimary)),
              ),
            ),
            KashiStepperButton(
                glyph: '+', tooltip: 'More', onTap: onMore, size: 48),
          ]),
        ),
      ]),
    );
  }
}
