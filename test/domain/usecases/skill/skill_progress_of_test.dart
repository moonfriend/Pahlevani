import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/usecases/skill/skill_position.dart';
import 'package:pahlevani/domain/usecases/skill/skill_progress_of.dart';

import '../../../fakes/skill_seed.dart';

double _towardsNext(List<PerformedSession> sessions) =>
    skillProgressOf(pushUpSkill, skillStep(pushUpSkill, sessions)).towardsNext;

void main() {
  group('the way to the next hurdle', () {
    test('nothing before the first one', () {
      expect(_towardsNext([]), 0);
      expect(
          _towardsNext([
            performed([30, 30], [20, 10])
          ]),
          0);
    });

    test('starts again right after a hurdle', () {
      expect(
          _towardsNext([
            performed([30, 30], [30, 30])
          ]),
          0);
    });

    test('grows with every session: 3 of the 5 from 60 to 100 reps', () {
      expect(
          _towardsNext([
            performed([42, 42], [42, 42])
          ]),
          closeTo(.6, .001));
    });

    test('nothing is left once the goal is reached', () {
      expect(
          _towardsNext([
            performed([20, 20], [20, 20], level: 72)
          ]),
          0);
    });
  });
}
