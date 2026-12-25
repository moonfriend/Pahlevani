import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/presentation/widgets/path/path_progress_marks.dart';

SkillProgress _skill({int done = 0, double towards = 0}) => SkillProgress(
    name: 'Push-up',
    goal: 'full push-up',
    standardsDone: done,
    standardsTotal: 3,
    sessionsToNextStandard: 2,
    towardsNext: towards,
    goalReached: done == 3);

Finder _stars(String state) => find.byWidgetPredicate((w) =>
    w.key is ValueKey<String> &&
    (w.key! as ValueKey<String>).value.startsWith('streak-$state-'));

void main() {
  Future<void> show(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(
          theme: PahlevaniTheme.light(),
          home: Scaffold(body: SizedBox(width: 300, child: child))));

  List<double> fills(WidgetTester tester) => tester
      .widgetList<FractionallySizedBox>(find.descendant(
          of: find.byType(HurdleBars),
          matching: find.byType(FractionallySizedBox)))
      .map((b) => b.widthFactor!)
      .toList();

  testWidgets('one star per session asked, gold for the done ones',
      (tester) async {
    await show(tester, const SessionStreak(done: 2, asked: 5));
    expect(_stars('done'), findsNWidgets(2));
    expect(_stars('open'), findsNWidgets(3));
  });

  testWidgets('more sessions than asked still fit the row', (tester) async {
    await show(tester, const SessionStreak(done: 7, asked: 3));
    expect(_stars('done'), findsNWidgets(3));
    expect(_stars('open'), findsNothing);
  });

  testWidgets('no session yet: every hurdle is empty', (tester) async {
    await show(tester, HurdleBars(progress: _skill(), hasTrained: false));
    expect(fills(tester), [0, 0, 0]);
  });

  testWidgets('one session but no hurdle: the first bar has a little in it',
      (tester) async {
    await show(tester, HurdleBars(progress: _skill(), hasTrained: true));
    expect(fills(tester), [HurdleBars.firstBit, 0, 0]);
  });

  testWidgets('between hurdles the next bar fills up', (tester) async {
    await show(tester,
        HurdleBars(progress: _skill(done: 1, towards: .6), hasTrained: true));
    expect(fills(tester), [1, .6, 0]);
  });

  testWidgets('all hurdles passed', (tester) async {
    await show(tester, HurdleBars(progress: _skill(done: 3), hasTrained: true));
    expect(fills(tester), [1, 1, 1]);
  });
}
