import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/progression/ladder_progress.dart';
import 'package:pahlevani/domain/entities/progression/ladder_set.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/progression/ladder_position.dart';
import 'package:pahlevani/domain/usecases/progression/ladder_progress_of.dart';

/// What happens once the reps of a workout are confirmed.
class FinishLadderRun {
  const FinishLadderRun({
    required TrainingSessionRepository sessions,
    required SessionRunRepository runs,
  })  : _sessions = sessions,
        _runs = runs;

  final TrainingSessionRepository _sessions;
  final SessionRunRepository _runs;

  /// The workout to store. [actual] holds the confirmed reps, one per set.
  static SessionRun runOf({
    required TrainingSession session,
    required List<LadderSet> sets,
    required List<int> actual,
    required DateTime completedAt,
  }) =>
      SessionRun(
        // The server doesn't know sessions made on this phone.
        sessionId: session.isUserCreated ? null : session.id,
        sessionTitle: session.title,
        completedAt: completedAt,
        ladders: [
          for (final MapEntry(key: ladder, value: level)
              in {for (final s in sets) s.progressionId: s.levelId}.entries)
            RunLadder(progressionId: ladder, levelId: level),
        ],
        sets: [
          for (final (i, set) in sets.indexed)
            RunSet(
              position: set.index + 1,
              movementId: set.movementId,
              progressionId: set.progressionId,
              targetReps: set.target,
              actualReps: actual[i],
            ),
        ],
      );

  /// The ladders on which [run] went so badly at the start of a level that
  /// the person should be asked about returning to the previous one.
  Future<List<Progression>> laddersToAskAbout(SessionRun run) async {
    final snapshot = await _sessions.getTrainingSessions();
    final earlier = await _runs.getRuns();
    return [
      for (final at in run.ladders)
        if (snapshot.laddersById[at.progressionId] case final ladder?)
          if (isFirstRunOfDay(ladder.id, earlier, run.completedAt) &&
              offersPreviousLevel(
                  ladder,
                  ladder.levels.indexWhere((l) => l.id == at.levelId),
                  [for (final s in run.setsOf(ladder.id)) s.targetReps],
                  [for (final s in run.setsOf(ladder.id)) s.actualReps]))
            ladder,
    ];
  }

  /// Stores [run], with the ladders in [goBackOn] returning to their
  /// previous level, and tells where that leaves the person.
  Future<List<LadderProgress>> save(SessionRun run,
      {Set<int> goBackOn = const {}}) async {
    await _runs.save(run.copyWith(ladders: [
      for (final l in run.ladders)
        RunLadder(
          progressionId: l.progressionId,
          levelId: l.levelId,
          wentBackALevel: goBackOn.contains(l.progressionId),
        ),
    ]));
    final DomainSnapshot snapshot = await _sessions.getTrainingSessions();
    return [
      for (final l in run.ladders)
        if ((
          snapshot.laddersById[l.progressionId],
          snapshot.ladderSteps[l.progressionId]
        )
            case (final ladder?, final step?))
          ladderProgressOf(ladder, step),
    ];
  }
}
