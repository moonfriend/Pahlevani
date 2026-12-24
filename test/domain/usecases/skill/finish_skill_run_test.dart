import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/skill/skill_set.dart';
import 'package:pahlevani/domain/usecases/skill/finish_skill_run.dart';

import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/skill_seed.dart';

void main() {
  final runs = FakeSessionRunRepository();
  final sessions = DynamicSessionRepository(
    stored: FakeTrainingSessionRepository(buildSkillSnapshot()),
    skills: FakeSkillRepository([pushUpSkill]),
    runs: runs,
    learnt: FakeLearntMovementsRepository(),
    enabled: true,
  );
  final finish = FinishSkillRun(sessions: sessions, runs: runs);
  setUp(runs.runs.clear);

  final level2 =
      skillRun([10, 10], [3, 3], level: 72, at: DateTime(2026, 12, 5, 10));

  test('builds the run from the confirmed reps', () {
    SkillSet set(int index) => SkillSet(
        index: index,
        movementId: 201,
        movementName: 'Wall push-up',
        skillId: 7,
        levelId: 71,
        target: 30,
        reached: 30);
    final at = DateTime(2026, 12, 5);
    final run = FinishSkillRun.runOf(
        session: pushUpSession,
        sets: [set(1), set(3)],
        actual: [30, 25],
        completedAt: at);
    expect(run.sessionId, 5);
    expect(run.completedAt, at);
    expect(run.skills.single.levelId, 71);
    expect([for (final s in run.sets) (s.position, s.targetReps, s.actualReps)],
        [(2, 30, 30), (4, 30, 25)]);
    expect(
        FinishSkillRun.runOf(
                session: pushUpSession.copyWith(isUserCreated: true),
                sets: [set(1)],
                actual: [30],
                completedAt: at)
            .sessionId,
        isNull);
  });

  test('asks after a big failure at the start of a level', () async {
    expect(await finish.skillsToAskAbout(level2), [pushUpSkill]);
    expect(await finish.skillsToAskAbout(skillRun([30, 30], [1, 1])), isEmpty);
  });

  test('does not ask on the second run of a day: it does not count', () async {
    runs.runs.add(
        skillRun([10, 10], [10, 10], level: 72, at: DateTime(2026, 12, 5, 8)));
    expect(await finish.skillsToAskAbout(level2), isEmpty);
  });

  test('yes goes back a level, no stays', () async {
    await finish.save(level2, goBackOn: {7});
    expect((await sessions.getTrainingSessions()).skillSteps[7]!.targets,
        [50, 50, 50]);
    runs.runs.clear();
    await finish.save(level2);
    expect((await sessions.getTrainingSessions()).skillSteps[7]!.targets,
        [10, 10]);
  });

  test('tells the progress after this run', () async {
    final progress = await finish.save(skillRun([42, 42], [42, 42]));
    expect(progress.single.sessionsToNextStandard, 2);
  });
}
