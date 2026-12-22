import 'package:equatable/equatable.dart';

/// A finished workout with the reps the person confirmed.
///
/// It has no id of its own: a person can't finish two workouts at the same
/// moment, so [completedAt] identifies it and the database hands out the id.
class SessionRun extends Equatable {
  const SessionRun({
    required this.sessionId,
    required this.sessionTitle,
    required this.completedAt,
    required this.ladders,
    required this.sets,
  });

  /// Null for a session the server doesn't know.
  final int? sessionId;
  final String sessionTitle;
  final DateTime completedAt;
  final List<RunLadder> ladders;
  final List<RunSet> sets;

  RunLadder? ladder(int progressionId) => ladders
      .where((l) => l.progressionId == progressionId)
      .fold(null, (_, l) => l);

  Iterable<RunSet> setsOf(int progressionId) =>
      sets.where((s) => s.progressionId == progressionId);

  SessionRun copyWith({List<RunLadder>? ladders}) => SessionRun(
        sessionId: sessionId,
        sessionTitle: sessionTitle,
        completedAt: completedAt,
        ladders: ladders ?? this.ladders,
        sets: sets,
      );

  @override
  List<Object?> get props =>
      [sessionId, sessionTitle, completedAt, ladders, sets];
}

/// Which level of a ladder a workout was at.
class RunLadder extends Equatable {
  const RunLadder({
    required this.progressionId,
    required this.levelId,
    this.wentBackALevel = false,
  });

  final int progressionId;
  final int levelId;

  /// The person chose to return to the previous level after this workout.
  final bool wentBackALevel;

  @override
  List<Object?> get props => [progressionId, levelId, wentBackALevel];
}

/// One set: what was asked and what was done.
class RunSet extends Equatable {
  const RunSet({
    required this.position,
    required this.exerciseId,
    required this.progressionId,
    required this.targetReps,
    required this.actualReps,
  });

  final int position;
  final int exerciseId;
  final int? progressionId;
  final int targetReps;
  final int actualReps;

  @override
  List<Object?> get props =>
      [position, exerciseId, progressionId, targetReps, actualReps];
}
