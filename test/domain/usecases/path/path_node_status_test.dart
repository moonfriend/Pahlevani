import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/path/class_progress.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';

PathNode _node({required List<PathItem> items}) => PathNode(
      id: 1,
      kind: PathNodeKind.godar,
      position: 0,
      title: 'Test Godar',
      items: items,
    );

PathProgress _done(Map<int, int> counts) => PathProgress(counts);

void main() {
  group('derivePathNodeStatus', () {
    test('a node with zero items is notStarted, not vacuously done', () {
      final status =
          derivePathNodeStatus(_node(items: const []), PathProgress.empty);
      expect(status, PathNodeStatus.notStarted);
    });

    test('no items completed is notStarted', () {
      final node = _node(items: const [
        QuotePathItem(id: 1, text: 'a'),
        QuotePathItem(id: 2, text: 'b'),
      ]);
      expect(derivePathNodeStatus(node, PathProgress.empty),
          PathNodeStatus.notStarted);
    });

    test('some but not all items completed is inProgress', () {
      final node = _node(items: const [
        QuotePathItem(id: 1, text: 'a'),
        QuotePathItem(id: 2, text: 'b'),
      ]);
      expect(
          derivePathNodeStatus(node, _done({1: 1})), PathNodeStatus.inProgress);
    });

    test('all items completed is done', () {
      final node = _node(items: const [
        QuotePathItem(id: 1, text: 'a'),
        QuotePathItem(id: 2, text: 'b'),
      ]);
      expect(
          derivePathNodeStatus(node, _done({1: 1, 2: 1})), PathNodeStatus.done);
    });

    test('unrelated completed ids do not count toward this node', () {
      final node = _node(items: const [QuotePathItem(id: 1, text: 'a')]);
      expect(derivePathNodeStatus(node, _done({999: 1})),
          PathNodeStatus.notStarted);
    });

    group('a class', () {
      final node = _node(items: const [
        SessionPathItem(id: 1, trainingSessionId: 7, repeatCount: 3),
      ]);
      PathNodeStatus after(int times, [List<bool> skillsFinished = const []]) =>
          derivePathNodeStatus(
              node,
              PathProgress(const {}, classes: {
                1: ClassProgress(timesDone: times, timesAsked: 3, skills: [
                  for (final finished in skillsFinished)
                    SkillProgress(
                        name: 'Push-up',
                        goal: 'full push-up',
                        standardsDone: finished ? 3 : 1,
                        standardsTotal: 3,
                        sessionsToNextStandard: 1,
                        goalReached: finished)
                ])
              }));

      test('without a skill only needs the number of times', () {
        expect(after(0), PathNodeStatus.notStarted);
        expect(after(2), PathNodeStatus.inProgress);
        expect(after(3), PathNodeStatus.done);
      });

      test('needs every skill in it finished too', () {
        expect(after(5, [true, false]), PathNodeStatus.inProgress);
        expect(after(2, [true, true]), PathNodeStatus.inProgress);
        expect(after(3, [true, true]), PathNodeStatus.done);
      });

      test('old counts stored for a session item have no say', () {
        expect(derivePathNodeStatus(node, _done({1: 3})),
            PathNodeStatus.notStarted);
      });
    });

    test('a count of zero (an un-ticked item) counts as not done', () {
      final node = _node(items: const [QuotePathItem(id: 1, text: 'a')]);
      expect(
          derivePathNodeStatus(node, _done({1: 0})), PathNodeStatus.notStarted);
    });
  });
}
