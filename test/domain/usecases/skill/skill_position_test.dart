import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/usecases/skill/skill_position.dart';

const _skill = Skill(id: 7, name: 'Push-up', goal: 'full push-up', levels: [
  SkillLevel(id: 71, movementId: 101, standards: [
    [30, 30],
    [50, 50],
    [50, 50, 50],
  ]),
  SkillLevel(id: 72, movementId: 102, standards: [
    [10, 10],
    [20, 20],
  ]),
]);

PerformedSession _session(int level, List<int> asked, List<int> done,
        {int day = 1, int hour = 10, bool completed = true}) =>
    PerformedSession(
      sessionId: 1,
      startedAt: DateTime(2026, 12, day, hour),
      completedAt: completed ? DateTime(2026, 12, day, hour, 20) : null,
      items: [
        // A warm-up, which has no say in the skill.
        const PerformedItem(position: 1, movementId: 9, asked: 5, done: 0),
        for (var i = 0; i < asked.length; i++)
          PerformedItem(
              position: i + 2,
              movementId: 101,
              skillLevelId: level,
              asked: asked[i],
              done: done[i]),
      ],
    );

SkillStep _after(PerformedSession session) => skillStep(_skill, [session]);

void main() {
  test('starts at the first standard of the first level', () {
    expect(skillStep(_skill, const []),
        const SkillStep(levelIndex: 0, targets: [30, 30]));
  });

  test('every set in full: 12% more', () {
    expect(_after(_session(71, [30, 30], [30, 30])).targets, [34, 33]);
    expect(_after(_session(71, [30, 30], [35, 30])).targets, [34, 33]);
  });

  test('one set short but above the limits: the same again', () {
    expect(_after(_session(71, [34, 33], [34, 30])).targets, [34, 33]);
    // Exactly on both limits is not below them: 80% of 100, 70% of a set.
    expect(_after(_session(71, [50, 50], [45, 35])).targets, [50, 50]);
  });

  test('below 80% of the total: one session back', () {
    expect(_after(_session(71, [50, 50], [40, 39])).targets, [47, 47]);
  });

  test('below 70% on one set: one session back', () {
    expect(_after(_session(71, [50, 50], [50, 34])).targets, [47, 47]);
  });

  test('the start was too hard: easier than the first standard', () {
    expect(_after(_session(71, [30, 30], [20, 10])).targets, [27, 27]);
  });

  test('last standard in full: the next level', () {
    expect(_after(_session(71, [50, 50, 50], [50, 50, 50])),
        const SkillStep(levelIndex: 1, targets: [10, 10]));
  });

  test('failing the first session of a level: the same session again', () {
    expect(_after(_session(72, [10, 10], [7, 7])),
        const SkillStep(levelIndex: 1, targets: [10, 10]));
    expect(_after(_session(72, [10, 10], [2, 0])),
        const SkillStep(levelIndex: 1, targets: [10, 10]));
  });

  test('later in a second level, failing goes one session back', () {
    expect(_after(_session(72, [11, 11], [5, 5])),
        const SkillStep(levelIndex: 1, targets: [10, 10]));
  });

  group('finished', () {
    const finished =
        SkillStep(levelIndex: 1, targets: [20, 20], goalReached: true);
    final goal = _session(72, [20, 20], [20, 20]);

    test('the last standard of the last level, done in full once', () {
      expect(_after(goal), finished);
      expect(_after(_session(72, [20, 20], [20, 19])).goalReached, isFalse);
    });

    test('stays finished, and the reps stay, whatever comes later', () {
      expect(
          skillStep(_skill, [
            goal,
            _session(72, [20, 20], [20, 20], day: 2),
            _session(72, [20, 20], [3, 0], day: 3),
          ]),
          finished);
    });

    test('a trainer adds a level: it goes on from there', () {
      final longer = Skill(id: 7, name: 'x', goal: 'y', levels: [
        ..._skill.levels,
        const SkillLevel(id: 73, movementId: 103, standards: [
          [5, 5],
        ]),
      ]);
      expect(skillStep(longer, [goal]),
          const SkillStep(levelIndex: 2, targets: [5, 5]));
    });
  });

  test('every session of a day counts', () {
    expect(
        skillStep(_skill, [
          _session(71, [34, 33], [34, 33], hour: 18),
          _session(71, [30, 30], [30, 30], hour: 9),
        ]).targets,
        [38, 37]);
  });

  test('a session left in the middle counts for nothing', () {
    expect(
        skillStep(_skill, [
          _session(71, [30, 30], [30, 30]),
          _session(71, [34, 33], [2, 0], day: 2, completed: false),
        ]).targets,
        [34, 33]);
    expect(
        _after(_session(72, [20, 20], [20, 20], completed: false)).goalReached,
        isFalse);
  });

  test('other skills have no say', () {
    expect(
        skillStep(_skill, [
          _session(71, [30, 30], [30, 30]),
          _session(81, [50, 50], [50, 50], day: 9),
        ]).targets,
        [34, 33]);
  });

  test('a trainer raised the first standard: growth goes on from her reps', () {
    const edited = Skill(id: 7, name: 'x', goal: 'y', levels: [
      SkillLevel(id: 71, movementId: 101, standards: [
        [40, 40],
      ]),
    ]);
    expect(
        skillStep(edited, [
          _session(71, [30, 30], [30, 30])
        ]).targets,
        [34, 33]);
  });
}
