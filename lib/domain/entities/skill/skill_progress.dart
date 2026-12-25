import 'package:equatable/equatable.dart';

/// How far someone is on a skill, for the preview, the Complete screen and
/// the Path. People read "hurdle" where the code and database say standard.
class SkillProgress extends Equatable {
  const SkillProgress({
    required this.name,
    required this.goal,
    required this.standardsDone,
    required this.standardsTotal,
    required this.sessionsToNextStandard,
    this.towardsNext = 0,
    required this.goalReached,
  });

  final String name;
  final String goal;

  /// Standards behind them, over all levels.
  final int standardsDone;
  final int standardsTotal;
  final int sessionsToNextStandard;

  /// Share of the way from the last standard to the next one, 0 up to (never
  /// reaching) 1. Before the first standard it is 0: there is no fixed start
  /// to measure from.
  final double towardsNext;
  final bool goalReached;

  @override
  List<Object?> get props => [
        name,
        goal,
        standardsDone,
        standardsTotal,
        sessionsToNextStandard,
        towardsNext,
        goalReached,
      ];
}
