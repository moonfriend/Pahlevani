import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/performed_session/played_item.dart';
import 'package:pahlevani/domain/usecases/performed_session/save_performed_session.dart';

import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/skill_seed.dart';

void main() {
  late FakePerformedSessionRepository log;
  late SavePerformedSession save;

  setUp(() {
    log = FakePerformedSessionRepository();
    save = SavePerformedSession(
      sessions: DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(buildSkillSnapshot()),
        skills: FakeSkillRepository([pushUpSkill]),
        performed: log,
        learnt: FakeLearntMovementsRepository(),
        enabled: true,
      ),
      performed: log,
    );
  });

  test('takes every item over, in its place', () {
    final startedAt = DateTime(2026, 12, 5, 9);
    final session = SavePerformedSession.sessionOf(
      session: pushUpSession,
      items: const [
        PlayedItem(
            index: 0,
            movementId: 203,
            movementName: 'Warm-up',
            asked: 2,
            done: 1),
        PlayedItem(
            index: 1,
            movementId: 201,
            movementName: 'Wall push-up',
            skillLevelId: 71,
            asked: 30,
            done: 25),
      ],
      startedAt: startedAt,
      pathNodeId: 10,
    );
    expect(
        session,
        PerformedSession(
            sessionId: 5,
            pathNodeId: 10,
            startedAt: startedAt,
            items: const [
              PerformedItem(position: 1, movementId: 203, asked: 2, done: 1),
              PerformedItem(
                  position: 2,
                  movementId: 201,
                  skillLevelId: 71,
                  asked: 30,
                  done: 25),
            ]));
    expect(session.isCompleted, isFalse);
  });

  test('the server gets no id of a session made on this phone', () {
    expect(
        SavePerformedSession.sessionOf(
                session: pushUpSession.copyWith(isUserCreated: true),
                items: const [],
                startedAt: DateTime(2026))
            .sessionId,
        isNull);
  });

  test('tells the progress after this session', () async {
    final progress = await save(performed([42, 42], [42, 42]));
    expect(log.sessions, hasLength(1));
    expect(progress.single.name, 'First push-up');
    expect(progress.single.sessionsToNextStandard, 2);
  });

  test('a session without a skill has no progress to tell', () async {
    expect(
        await save(PerformedSession(
            sessionId: 1,
            startedAt: DateTime(2026),
            completedAt: DateTime(2026),
            items: const [
              PerformedItem(position: 1, movementId: 203, asked: 2, done: 2)
            ])),
        isEmpty);
  });
}
