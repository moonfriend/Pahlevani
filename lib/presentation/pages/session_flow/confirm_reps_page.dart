import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/performed_session/played_item.dart';
import '../../widgets/kashi/kashi_action_button.dart';
import '../../widgets/kashi/kashi_stepper_button.dart';

/// The end of a session: every counted move with the reps the player got to,
/// to confirm or correct in one go. The next session is worked out from these
/// numbers. Leaving with Back keeps them as they were counted.
///
/// No comparison with last time, by design.
class ConfirmRepsPage extends StatefulWidget {
  const ConfirmRepsPage({super.key, required this.items, required this.onSave});

  final List<PlayedItem> items;

  /// The confirmed reps, one per item.
  final ValueChanged<List<int>> onSave;

  @override
  State<ConfirmRepsPage> createState() => _ConfirmRepsPageState();
}

class _ConfirmRepsPageState extends State<ConfirmRepsPage> {
  late final List<int> _reps = [for (final i in widget.items) i.done];

  static const double _maxContentWidth = 560;

  void _change(int set, int by) => setState(() => _reps[set] += by);

  /// "Wall push-up · set 2"; a move that is there once needs no number.
  String _name(int i) {
    final item = widget.items[i];
    bool isSameMove(PlayedItem other) => other.movementId == item.movementId;
    if (widget.items.where(isSameMove).length == 1) return item.movementName;
    final number = widget.items.take(i + 1).where(isSameMove).length;
    return '${item.movementName} · set $number';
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
                      for (var i = 0; i < widget.items.length; i++)
                        _SetRow(
                          key: ValueKey('confirm-set-$i'),
                          name: _name(i),
                          target: widget.items[i].asked,
                          reps: _reps[i],
                          onFewer: _reps[i] > 0 ? () => _change(i, -1) : null,
                          onMore: () => _change(i, 1),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
                  child: KashiActionButton(
                      label: 'Save',
                      onPressed: () => widget.onSave(List.unmodifiable(_reps))),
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
