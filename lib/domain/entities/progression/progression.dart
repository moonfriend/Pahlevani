import 'package:equatable/equatable.dart';

/// A trainer's ladder towards a goal: levels, one exercise each.
class Progression extends Equatable {
  const Progression({
    required this.id,
    required this.name,
    required this.goal,
    required this.levels,
  });

  final int id;
  final String name;

  /// The trainer's words for where this leads ("full push-up").
  final String goal;

  /// In order, first to last.
  final List<ProgressionLevel> levels;

  @override
  List<Object?> get props => [id, name, goal, levels];
}

/// One exercise of a ladder and the standards to reach with it.
class ProgressionLevel extends Equatable {
  const ProgressionLevel({
    required this.id,
    required this.exerciseId,
    required this.standards,
    this.growthPercent = 12,
    this.regressBelowPercent = 80,
    this.regressBelowSetPercent = 70,
  });

  final int id;
  final int exerciseId;

  /// The milestones, as reps per set: `[[30, 30], [50, 50]]`. Totals rise.
  final List<List<int>> standards;

  /// How much the total grows from one session to the next.
  final int growthPercent;

  /// Below this share of the session's total, the next session is easier.
  final int regressBelowPercent;

  /// Below this share of any single set, the next session is easier.
  final int regressBelowSetPercent;

  @override
  List<Object?> get props => [
        id,
        exerciseId,
        standards,
        growthPercent,
        regressBelowPercent,
        regressBelowSetPercent,
      ];
}

/// Where someone stands on a ladder: the session they do next.
class LadderStep extends Equatable {
  const LadderStep({
    required this.levelIndex,
    required this.targets,
    this.goalReached = false,
  });

  final int levelIndex;

  /// Reps per set.
  final List<int> targets;

  /// The last level's last standard was done in full.
  final bool goalReached;

  @override
  List<Object?> get props => [levelIndex, targets, goalReached];
}
