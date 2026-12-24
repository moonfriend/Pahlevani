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
    required this.skills,
    required this.sets,
  });

  /// Null for a session the server doesn't know.
  final int? sessionId;
  final String sessionTitle;
  final DateTime completedAt;
  final List<RunSkill> skills;
  final List<RunSet> sets;

  RunSkill? skill(int skillId) =>
      skills.where((l) => l.skillId == skillId).fold(null, (_, l) => l);

  Iterable<RunSet> setsOf(int skillId) =>
      sets.where((s) => s.skillId == skillId);

  SessionRun copyWith({List<RunSkill>? skills}) => SessionRun(
        sessionId: sessionId,
        sessionTitle: sessionTitle,
        completedAt: completedAt,
        skills: skills ?? this.skills,
        sets: sets,
      );

  @override
  List<Object?> get props =>
      [sessionId, sessionTitle, completedAt, skills, sets];
}

/// Which level of a skill a workout was at.
class RunSkill extends Equatable {
  const RunSkill({
    required this.skillId,
    required this.levelId,
    this.wentBackALevel = false,
  });

  final int skillId;
  final int levelId;

  /// The person chose to return to the previous level after this workout.
  final bool wentBackALevel;

  @override
  List<Object?> get props => [skillId, levelId, wentBackALevel];
}

/// One set: what was asked and what was done.
class RunSet extends Equatable {
  const RunSet({
    required this.position,
    required this.movementId,
    required this.skillId,
    required this.targetReps,
    required this.actualReps,
  });

  final int position;
  final int movementId;
  final int? skillId;
  final int targetReps;
  final int actualReps;

  @override
  List<Object?> get props =>
      [position, movementId, skillId, targetReps, actualReps];
}
