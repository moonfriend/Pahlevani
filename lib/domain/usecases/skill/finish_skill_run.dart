import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/entities/skill/skill_set.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/skill/session_run.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/skill/skill_position.dart';
import 'package:pahlevani/domain/usecases/skill/skill_progress_of.dart';

/// What happens once the reps of a workout are confirmed.
class FinishSkillRun {
  const FinishSkillRun({
    required TrainingSessionRepository sessions,
    required SessionRunRepository runs,
  })  : _sessions = sessions,
        _runs = runs;

  final TrainingSessionRepository _sessions;
  final SessionRunRepository _runs;

  /// The workout to store. [actual] holds the confirmed reps, one per set.
  static SessionRun runOf({
    required TrainingSession session,
    required List<SkillSet> sets,
    required List<int> actual,
    required DateTime completedAt,
  }) =>
      SessionRun(
        // The server doesn't know sessions made on this phone.
        sessionId: session.isUserCreated ? null : session.id,
        sessionTitle: session.title,
        completedAt: completedAt,
        skills: [
          for (final MapEntry(key: skill, value: level)
              in {for (final s in sets) s.skillId: s.levelId}.entries)
            RunSkill(skillId: skill, levelId: level),
        ],
        sets: [
          for (final (i, set) in sets.indexed)
            RunSet(
              position: set.index + 1,
              movementId: set.movementId,
              skillId: set.skillId,
              targetReps: set.target,
              actualReps: actual[i],
            ),
        ],
      );

  /// The skills on which [run] went so badly at the start of a level that
  /// the person should be asked about returning to the previous one.
  Future<List<Skill>> skillsToAskAbout(SessionRun run) async {
    final snapshot = await _sessions.getTrainingSessions();
    final earlier = await _runs.getRuns();
    return [
      for (final at in run.skills)
        if (snapshot.skillsById[at.skillId] case final skill?)
          if (isFirstRunOfDay(skill.id, earlier, run.completedAt) &&
              offersPreviousLevel(
                  skill,
                  skill.levels.indexWhere((l) => l.id == at.levelId),
                  [for (final s in run.setsOf(skill.id)) s.targetReps],
                  [for (final s in run.setsOf(skill.id)) s.actualReps]))
            skill,
    ];
  }

  /// Stores [run], with the skills in [goBackOn] returning to their
  /// previous level, and tells where that leaves the person.
  Future<List<SkillProgress>> save(SessionRun run,
      {Set<int> goBackOn = const {}}) async {
    await _runs.save(run.copyWith(skills: [
      for (final l in run.skills)
        RunSkill(
          skillId: l.skillId,
          levelId: l.levelId,
          wentBackALevel: goBackOn.contains(l.skillId),
        ),
    ]));
    final DomainSnapshot snapshot = await _sessions.getTrainingSessions();
    return [
      for (final l in run.skills)
        if ((snapshot.skillsById[l.skillId], snapshot.skillSteps[l.skillId])
            case (final skill?, final step?))
          skillProgressOf(skill, step),
    ];
  }
}
