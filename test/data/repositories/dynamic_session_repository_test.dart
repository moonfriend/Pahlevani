import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/mappers/row_to_domain.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/data/models/hive_models.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/progression/ladder_progress.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/usecases/progression/ladder_progress_of.dart';

import '../../fakes/fake_learnt_exercises_repository.dart';
import '../../fakes/fake_progression.dart';
import '../../fakes/fake_training_session_repository.dart';
import '../../fakes/ladder_seed.dart';
import '../../fakes/test_seed_data.dart';

void main() {
  late FakeSessionRunRepository runs;
  late FakeProgressionRepository ladders;
  late FakeLearntExercisesRepository learnt;

  setUp(() {
    runs = FakeSessionRunRepository();
    ladders = FakeProgressionRepository([pushUpLadder]);
    learnt = FakeLearntExercisesRepository();
  });

  DynamicSessionRepository repository(
          {DomainSnapshot? stored, bool enabled = true}) =>
      DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(stored ?? buildLadderSnapshot()),
        ladders: ladders,
        runs: runs,
        learnt: learnt,
        enabled: enabled,
      );

  /// (exercise, reps) of today's session; Learn as reps 0.
  Future<List<(int, int)>> today() async => [
        for (final i
            in (await repository().getTrainingSessions()).itemsBySessionId[5]!)
          (i.exerciseId, i.isLearn ? 0 : (i.prescription as RepsPresc).count)
      ];

  test('first time: Learn plays, the third set is not there', () async {
    expect(await today(), [(203, 2), (201, 0), (201, 30), (204, 2), (201, 30)]);
  });

  test('once learnt, Learn is gone and the sets grow', () async {
    learnt.learntIds.add(201);
    runs.runs.add(ladderRun([30, 30], [30, 30]));
    expect(await today(), [(203, 2), (201, 34), (204, 2), (201, 33)]);
  });

  test('the third set appears evenly spread; other moves stay', () async {
    learnt.learntIds.add(201);
    runs.runs.add(ladderRun([50, 50], [50, 50]));
    expect(
        await today(), [(203, 2), (201, 38), (204, 2), (201, 37), (201, 37)]);
  });

  test('a new level changes the exercise; Learn does not come back', () async {
    learnt.learntIds.add(201);
    runs.runs.add(ladderRun([50, 50, 50], [50, 50, 50]));
    expect(await today(), [(203, 2), (202, 10), (204, 2), (202, 10)]);
  });

  test('an unknown ladder plays the fallback reps', () async {
    ladders.ladders = {};
    learnt.learntIds.add(201);
    expect(await today(), [(203, 2), (201, 2), (204, 2), (201, 2), (201, 2)]);
  });

  test('a ladder set counts reps, a normal move keeps its setting', () async {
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

  test('a sync also fetches ladders and runs', () async {
    await repository().syncFromRemote();
    await repository().getTrainingSessions(refresh: true);
    expect((ladders.syncs, runs.syncs), (2, 2));
  });

  test('switched off: hides only sessions that need it, syncs nothing',
      () async {
    final both = buildTestSnapshot();
    final ladder = buildLadderSnapshot();
    final off = repository(
        enabled: false,
        stored: DomainSnapshot(
          sessionsById: {...both.sessionsById, ...ladder.sessionsById},
          itemsBySessionId: {
            ...both.itemsBySessionId,
            ...ladder.itemsBySessionId
          },
          exercisesById: {...both.exercisesById, ...ladder.exercisesById},
        ));
    final result = await off.syncFromRemote();
    expect(result.sessionsById.keys, [1, 2]);
    expect(result.itemsBySessionId.keys, [1, 2]);
    expect((ladders.syncs, runs.syncs), (0, 0));
  });

  group('item fields survive', () {
    const json = {
      'training_session_id': 5,
      'exercise_id': 201,
      'position': 3,
      'reps_to_do': 30,
      'kind': 'learn',
      'progression_id': 7,
    };

    void check(TrainingItem item) {
      expect(item.kind, TrainingItemKind.learn);
      expect(item.progressionId, 7);
    }

    test('from the server',
        () => check(mapItem(TrainingItemRow.fromJson(json))));
    test('from the device cache',
        () => check(HiveTrainingSessionItem.fromJson(json).toDomain()));

    test('a row from before the migration is a plain exercise', () {
      final old = {...json}
        ..remove('kind')
        ..remove('progression_id');
      for (final item in [
        mapItem(TrainingItemRow.fromJson(old)),
        HiveTrainingSessionItem.fromJson(old).toDomain(),
      ]) {
        expect(item.kind, TrainingItemKind.exercise);
        expect(item.progressionId, isNull);
      }
    });
  });

  group('progress', () {
    Future<LadderProgress> progress() async {
      final snap = await repository().getTrainingSessions();
      return ladderProgressOf(snap.laddersById[7]!, snap.ladderSteps[7]!);
    }

    test('at the start', () async {
      expect(
          await progress(),
          const LadderProgress(
              goal: 'full push-up',
              standardsDone: 0,
              standardsTotal: 5,
              sessionsToNextStandard: 1,
              goalReached: false));
    });

    test('two more sessions to 50-50', () async {
      runs.runs.add(ladderRun([42, 42], [42, 42]));
      final p = await progress();
      expect((p.standardsDone, p.sessionsToNextStandard), (1, 2));
    });

    test('a new level keeps the earlier standards', () async {
      runs.runs.add(ladderRun([50, 50, 50], [50, 50, 50]));
      expect((await progress()).standardsDone, 3);
    });

    test('goal reached: all of them', () async {
      runs.runs.add(ladderRun([20, 20], [20, 20], level: 72));
      final p = await progress();
      expect((p.standardsDone, p.goalReached), (5, true));
    });
  });
}
