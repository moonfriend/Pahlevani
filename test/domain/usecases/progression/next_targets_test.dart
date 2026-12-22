import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/usecases/progression/next_targets.dart';

void main() {
  final cases =
      jsonDecode(File('test/fixtures/ladder_cases.json').readAsStringSync())
          as Map;

  group('levelSessions (examples shared with admin)', () {
    for (final c in (cases['level_sessions'] as List).cast<Map>()) {
      test(c['name'] as String, () {
        final level = ProgressionLevel(
          id: 1,
          exerciseId: 1,
          standards: _lists(c['standards']),
          growthPercent: c['growth_percent'] as int,
        );
        expect(levelSessions(level), _lists(c['sessions']));
      });
    }
  });

  const level = ProgressionLevel(id: 1, exerciseId: 1, standards: [
    [30, 30],
    [50, 50],
    [50, 50, 50],
  ]);

  test('easier: one session back, also across a standard', () {
    expect(easierTargets(level, [38, 37]), [34, 33]);
    expect(easierTargets(level, [50, 50]), [47, 47]);
    expect(easierTargets(level, [38, 37, 37]), [50, 50]);
  });

  test('easier than the first standard keeps its shape, down to one rep', () {
    expect(easierTargets(level, [30, 30]), [27, 27]);
    expect(easierTargets(level, [27, 27]), [24, 24]);
    expect(easierTargets(level, [1, 1]), [1, 0]);
    expect(easierTargets(level, [1, 0]), [1, 0]);
  });

  test('harder climbs back to the first standard and stops there', () {
    expect(harderTargets(level, [24, 24]), [27, 27]);
    expect(harderTargets(level, [27, 27]), [30, 30]);
  });

  test('harder is null once the last standard is done', () {
    expect(harderTargets(level, [50, 50, 50]), isNull);
    expect(harderTargets(level, [60, 60, 60]), isNull);
  });

  test('sessions to the next standard include the one that reaches it', () {
    expect(sessionsToNextStandard(level, [47, 47]), 2);
    expect(sessionsToNextStandard(level, [50, 50]), 1);
    expect(sessionsToNextStandard(level, [34, 33]), 5);
    expect(sessionsToNextStandard(level, [27, 27]), 2);
  });
}

List<List<int>> _lists(Object? json) =>
    [for (final l in json! as List) (l as List).cast<int>()];
