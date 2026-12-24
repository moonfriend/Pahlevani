import 'package:equatable/equatable.dart';

/// A trainer's skill towards a goal: levels, one exercise each.
class Skill extends Equatable {
  const Skill({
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
  final List<SkillLevel> levels;

  @override
  List<Object?> get props => [id, name, goal, levels];
}

/// One exercise of a skill and the standards to reach with it.
class SkillLevel extends Equatable {
  const SkillLevel({
    required this.id,
    required this.movementId,
    required this.standards,
    this.growthPercent = 12,
    this.regressBelowPercent = 80,
    this.regressBelowSetPercent = 70,
  });

  final int id;
  final int movementId;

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
        movementId,
        standards,
        growthPercent,
        regressBelowPercent,
        regressBelowSetPercent,
      ];
}

/// Where someone stands on a skill: the session they do next.
class SkillStep extends Equatable {
  const SkillStep({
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
