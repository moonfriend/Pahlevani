import 'package:equatable/equatable.dart';

/// How far someone is on a ladder, for the preview and the Complete screen.
class LadderProgress extends Equatable {
  const LadderProgress({
    required this.goal,
    required this.standardsDone,
    required this.standardsTotal,
    required this.sessionsToNextStandard,
    required this.goalReached,
  });

  final String goal;

  /// Standards behind them, over all levels.
  final int standardsDone;
  final int standardsTotal;
  final int sessionsToNextStandard;
  final bool goalReached;

  @override
  List<Object?> get props => [
        goal,
        standardsDone,
        standardsTotal,
        sessionsToNextStandard,
        goalReached,
      ];
}
