import 'package:equatable/equatable.dart';

/// How far someone is on a skill, for the preview and the Complete screen.
class SkillProgress extends Equatable {
  const SkillProgress({
    required this.name,
    required this.goal,
    required this.standardsDone,
    required this.standardsTotal,
    required this.sessionsToNextStandard,
    required this.goalReached,
  });

  final String name;
  final String goal;

  /// Standards behind them, over all levels.
  final int standardsDone;
  final int standardsTotal;
  final int sessionsToNextStandard;
  final bool goalReached;

  @override
  List<Object?> get props => [
        name,
        goal,
        standardsDone,
        standardsTotal,
        sessionsToNextStandard,
        goalReached,
      ];
}
