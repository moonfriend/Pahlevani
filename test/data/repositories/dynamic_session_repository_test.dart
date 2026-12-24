import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/mappers/row_to_domain.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/data/models/hive_models.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/usecases/skill/skill_progress_of.dart';

import '../../fakes/fake_learnt_movements_repository.dart';
import '../../fakes/fake_skill.dart';
import '../../fakes/fake_training_session_repository.dart';
import '../../fakes/skill_seed.dart';
import '../../fakes/test_seed_data.dart';

void main() {
  late FakePerformedSessionRepository log;
  late FakeSkillRepository skills;
  late FakeLearntMovementsRepository learnt;

  setUp(() {
    log = FakePerformedSessionRepository();
    skills = FakeSkillRepository([pushUpSkill]);
    learnt = FakeLearntMovementsRepository();
  });

  DynamicSessionRepository repository(
          {DomainSnapshot? stored, bool enabled = true}) =>
      DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(stored ?? buildSkillSnapshot()),
        skills: skills,
        performed: log,
        learnt: learnt,
        enabled: enabled,
      );

  /// (exercise, reps) of today's session; Learn as reps 0.
  Future<List<(int, int)>> today() async => [
        for (final i
            in (await repository().getTrainingSessions()).itemsBySessionId[5]!)
          (i.movementId, i.isLearn ? 0 : (i.prescription as RepsPresc).count)
      ];

  test('first time: Learn plays, the third set is not there', () async {
    expect(await today(), [(203, 2), (201, 0), (201, 30), (204, 2), (201, 30)]);
  });

  test('once learnt, Learn is gone and the sets grow', () async {
    learnt.learntIds.add(201);
    log.sessions.add(performed([30, 30], [30, 30]));
    expect(await today(), [(203, 2), (201, 34), (204, 2), (201, 33)]);
  });

  test('the third set appears evenly spread; other moves stay', () async {
    learnt.learntIds.add(201);
    log.sessions.add(performed([50, 50], [50, 50]));
    expect(
        await today(), [(203, 2), (201, 38), (204, 2), (201, 37), (201, 37)]);
  });

  test('a new level changes the movement; Learn does not come back', () async {
    learnt.learntIds.add(201);
    log.sessions.add(performed([50, 50, 50], [50, 50, 50]));
    expect(await today(), [(203, 2), (202, 10), (204, 2), (202, 10)]);
  });

  test('an unknown skill plays the fallback reps', () async {
    skills.skills = {};
    learnt.learntIds.add(201);
    expect(await today(), [(203, 2), (201, 2), (204, 2), (201, 2), (201, 2)]);
  });

  test('a skill set counts reps, a normal move keeps its setting', () async {
    final items =
        (await repository().getTrainingSessions()).itemsBySessionId[5]!;
    expect([for (final i in items) i.isTracked],
        [false, false, true, false, true]);
  });

  test('ordinary sessions come out unchanged', () async {
    final stored = buildTestSnapshot();
    final result = await repository(stored: stored).getTrainingSessions();
    expect(result.sessionsById, stored.sessionsById);
    expect(result.itemsBySessionId, stored.itemsBySessionId);
  });

  test('a sync also fetches skills and performed sessions', () async {
    await repository().syncFromRemote();
    await repository().getTrainingSessions(refresh: true);
    expect((skills.syncs, log.syncs), (2, 2));
  });

  test('switched off: hides only sessions that need it, syncs nothing',
      () async {
    final both = buildTestSnapshot();
    final skill = buildSkillSnapshot();
    final off = repository(
        enabled: false,
        stored: DomainSnapshot(
          sessionsById: {...both.sessionsById, ...skill.sessionsById},
          itemsBySessionId: {
            ...both.itemsBySessionId,
            ...skill.itemsBySessionId
          },
          movementsById: {...both.movementsById, ...skill.movementsById},
        ));
    final result = await off.syncFromRemote();
    expect(result.sessionsById.keys, [1, 2]);
    expect(result.itemsBySessionId.keys, [1, 2]);
    expect((skills.syncs, log.syncs), (0, 0));
  });

  group('item fields survive', () {
    const json = {
      'training_session_id': 5,
      'movement_id': 201,
      'position': 3,
      'reps_to_do': 30,
      'kind': 'learn',
      'skill_id': 7,
    };

    void check(TrainingItem item) {
      expect(item.kind, TrainingItemKind.learn);
      expect(item.skillId, 7);
    }

    test('from the server',
        () => check(mapItem(TrainingItemRow.fromJson(json))));
    test('from the device cache',
        () => check(HiveTrainingSessionItem.fromJson(json).toDomain()));

    test('a row from before the migration is a plain movement', () {
      final old = {...json}
        ..remove('kind')
        ..remove('skill_id');
      for (final item in [
        mapItem(TrainingItemRow.fromJson(old)),
        HiveTrainingSessionItem.fromJson(old).toDomain(),
      ]) {
        expect(item.kind, TrainingItemKind.exercise);
        expect(item.skillId, isNull);
      }
    });
  });

  group('progress', () {
    Future<SkillProgress> progress() async {
      final snap = await repository().getTrainingSessions();
      return skillProgressOf(snap.skillsById[7]!, snap.skillSteps[7]!);
    }

    test('at the start', () async {
      expect(
          await progress(),
          const SkillProgress(
              name: 'First push-up',
              goal: 'full push-up',
              standardsDone: 0,
              standardsTotal: 5,
              sessionsToNextStandard: 1,
              goalReached: false));
    });

    test('two more sessions to 50-50', () async {
      log.sessions.add(performed([42, 42], [42, 42]));
      final p = await progress();
      expect((p.standardsDone, p.sessionsToNextStandard), (1, 2));
    });

    test('a new level keeps the earlier standards', () async {
      log.sessions.add(performed([50, 50, 50], [50, 50, 50]));
      expect((await progress()).standardsDone, 3);
    });

    test('goal reached: all of them', () async {
      log.sessions.add(performed([20, 20], [20, 20], level: 72));
      final p = await progress();
      expect((p.standardsDone, p.goalReached), (5, true));
    });
  });
}
