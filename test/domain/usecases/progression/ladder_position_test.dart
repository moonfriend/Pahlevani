import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/usecases/progression/ladder_position.dart';

const _ladder =
    Progression(id: 7, name: 'Push-up', goal: 'full push-up', levels: [
  ProgressionLevel(id: 71, exerciseId: 101, standards: [
    [30, 30],
    [50, 50],
    [50, 50, 50],
  ]),
  ProgressionLevel(id: 72, exerciseId: 102, standards: [
    [10, 10],
    [20, 20],
  ]),
]);

SessionRun _run(int level, List<int> target, List<int> actual,
        {int day = 1, int hour = 10, bool wentBack = false, int ladder = 7}) =>
    SessionRun(
      sessionId: 1,
      sessionTitle: 'Push',
      completedAt: DateTime(2026, 12, day, hour),
      ladders: [
        RunLadder(
            progressionId: ladder, levelId: level, wentBackALevel: wentBack)
      ],
      sets: [
        for (var i = 0; i < target.length; i++)
          RunSet(
              position: i + 1,
              exerciseId: 101,
              progressionId: ladder,
              targetReps: target[i],
              actualReps: actual[i]),
      ],
    );

LadderStep _after(SessionRun run) => ladderStep(_ladder, [run]);

void main() {
  test('starts at the first standard of the first level', () {
    expect(ladderStep(_ladder, const []),
        const LadderStep(levelIndex: 0, targets: [30, 30]));
  });

  test('every set in full: 12% more', () {
    expect(_after(_run(71, [30, 30], [30, 30])).targets, [34, 33]);
    expect(_after(_run(71, [30, 30], [35, 30])).targets, [34, 33]);
  });

  test('one set short but above the limits: the same again', () {
    expect(_after(_run(71, [34, 33], [34, 30])).targets, [34, 33]);
    // Exactly on both limits is not below them: 80% of 100, 70% of a set.
    expect(_after(_run(71, [50, 50], [45, 35])).targets, [50, 50]);
  });

  test('below 80% of the total: one session back', () {
    expect(_after(_run(71, [50, 50], [40, 39])).targets, [47, 47]);
  });

  test('below 70% on one set: one session back', () {
    expect(_after(_run(71, [50, 50], [50, 34])).targets, [47, 47]);
  });

  test('the start was too hard: easier than the first standard', () {
    expect(_after(_run(71, [30, 30], [20, 10])).targets, [27, 27]);
  });

  test('last standard in full: the next level', () {
    expect(_after(_run(71, [50, 50, 50], [50, 50, 50])),
        const LadderStep(levelIndex: 1, targets: [10, 10]));
  });

  group('failing at the start of a level', () {
    test('stays there by default, however big the failure', () {
      expect(_after(_run(72, [10, 10], [7, 7])),
          const LadderStep(levelIndex: 1, targets: [10, 10]));
      expect(_after(_run(72, [10, 10], [2, 0])),
          const LadderStep(levelIndex: 1, targets: [10, 10]));
    });

    test('goes to the end of the previous level when the person said yes', () {
      expect(_after(_run(72, [10, 10], [2, 0], wentBack: true)),
          const LadderStep(levelIndex: 0, targets: [50, 50, 50]));
    });

    test('asks only below 70% of the total', () {
      expect(offersPreviousLevel(_ladder, 1, [10, 10], [7, 6]), isTrue);
      expect(offersPreviousLevel(_ladder, 1, [10, 10], [7, 7]), isFalse);
    });

    test('never asks in the first level or later in a level', () {
      expect(offersPreviousLevel(_ladder, 0, [30, 30], [1, 1]), isFalse);
      expect(offersPreviousLevel(_ladder, 1, [11, 11], [1, 1]), isFalse);
    });
  });

  test('later in a second level, failing goes one session back', () {
    expect(_after(_run(72, [11, 11], [5, 5])),
        const LadderStep(levelIndex: 1, targets: [10, 10]));
  });

  test('the last standard of the last level: goal reached, stay there', () {
    expect(_after(_run(72, [20, 20], [20, 20])),
        const LadderStep(levelIndex: 1, targets: [20, 20], goalReached: true));
  });

  test('only the first run of a day counts', () {
    final runs = [
      _run(71, [30, 30], [30, 30], hour: 18),
      _run(71, [30, 30], [5, 5], hour: 9),
    ];
    expect(ladderStep(_ladder, runs).targets, [27, 27]);
    expect(
        isFirstRunOfDay(_ladder.id, runs, DateTime(2026, 12, 1, 20)), isFalse);
    expect(isFirstRunOfDay(_ladder.id, runs, DateTime(2026, 12, 2, 8)), isTrue);
  });

  test('the latest day decides, in any order, and other ladders do not', () {
    expect(
        ladderStep(_ladder, [
          _run(71, [34, 33], [34, 33], day: 3),
          _run(71, [30, 30], [30, 30]),
          _run(71, [50, 50], [50, 50], day: 9, ladder: 8),
        ]).targets,
        [38, 37]);
  });

  test('a trainer raised the first standard: growth goes on from her reps', () {
    const edited = Progression(id: 7, name: 'x', goal: 'y', levels: [
      ProgressionLevel(id: 71, exerciseId: 101, standards: [
        [40, 40],
      ]),
    ]);
    expect(
        ladderStep(edited, [
          _run(71, [30, 30], [30, 30])
        ]).targets,
        [34, 33]);
  });
}
