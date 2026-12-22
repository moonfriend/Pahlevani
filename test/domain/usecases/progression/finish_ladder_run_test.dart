import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/progression/ladder_set.dart';
import 'package:pahlevani/domain/usecases/progression/finish_ladder_run.dart';

import '../../../fakes/fake_learnt_exercises_repository.dart';
import '../../../fakes/fake_progression.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/ladder_seed.dart';

void main() {
  final runs = FakeSessionRunRepository();
  final sessions = DynamicSessionRepository(
    stored: FakeTrainingSessionRepository(buildLadderSnapshot()),
    ladders: FakeProgressionRepository([pushUpLadder]),
    runs: runs,
    learnt: FakeLearntExercisesRepository(),
    enabled: true,
  );
  final finish = FinishLadderRun(sessions: sessions, runs: runs);
  setUp(runs.runs.clear);

  final level2 =
      ladderRun([10, 10], [3, 3], level: 72, at: DateTime(2026, 12, 5, 10));

  test('builds the run from the confirmed reps', () {
    LadderSet set(int index) => LadderSet(
        index: index,
        exerciseId: 201,
        exerciseName: 'Wall push-up',
        progressionId: 7,
        levelId: 71,
        target: 30,
        reached: 30);
    final at = DateTime(2026, 12, 5);
    final run = FinishLadderRun.runOf(
        session: pushUpSession,
        sets: [set(1), set(3)],
        actual: [30, 25],
        completedAt: at);
    expect(run.sessionId, 5);
    expect(run.completedAt, at);
    expect(run.ladders.single.levelId, 71);
    expect([for (final s in run.sets) (s.position, s.targetReps, s.actualReps)],
        [(2, 30, 30), (4, 30, 25)]);
    expect(
        FinishLadderRun.runOf(
                session: pushUpSession.copyWith(isUserCreated: true),
                sets: [set(1)],
                actual: [30],
                completedAt: at)
            .sessionId,
        isNull);
  });

  test('asks after a big failure at the start of a level', () async {
    expect(await finish.laddersToAskAbout(level2), [pushUpLadder]);
    expect(
        await finish.laddersToAskAbout(ladderRun([30, 30], [1, 1])), isEmpty);
  });

  test('does not ask on the second run of a day: it does not count', () async {
    runs.runs.add(
        ladderRun([10, 10], [10, 10], level: 72, at: DateTime(2026, 12, 5, 8)));
    expect(await finish.laddersToAskAbout(level2), isEmpty);
  });

  test('yes goes back a level, no stays', () async {
    await finish.save(level2, goBackOn: {7});
    expect((await sessions.getTrainingSessions()).ladderSteps[7]!.targets,
        [50, 50, 50]);
    runs.runs.clear();
    await finish.save(level2);
    expect((await sessions.getTrainingSessions()).ladderSteps[7]!.targets,
        [10, 10]);
  });

  test('tells the progress after this run', () async {
    final progress = await finish.save(ladderRun([42, 42], [42, 42]));
    expect(progress.single.sessionsToNextStandard, 2);
  });
}
