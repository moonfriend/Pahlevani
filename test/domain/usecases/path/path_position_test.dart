import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/usecases/path/path_position.dart';

PathNode _node(int id, int position, List<PathItem> items) => PathNode(
      id: id,
      kind: PathNodeKind.godar,
      position: position,
      title: 'Node $id',
      items: items,
    );

PathDetail _path(List<PathNode> nodes) =>
    PathDetail(id: 1, name: 'Main Path', nodes: nodes);

void main() {
  group('deriveCurrentNode', () {
    final path = _path([
      _node(10, 0, const [QuotePathItem(id: 100, text: 'pre-entry')]),
      _node(11, 1, const [
        SessionPathItem(id: 110, trainingSessionId: 7, repeatCount: 2),
      ]),
      _node(12, 2, const [QuotePathItem(id: 120, text: 'later')]),
    ]);

    test('a new user is on node 0, the pre-entry stop', () {
      expect(deriveCurrentNode(path, PathProgress.empty)?.id, 10);
    });

    test('moves on once every item of a stop is done', () {
      expect(deriveCurrentNode(path, PathProgress(const {100: 1}))?.id, 11);
    });

    test('a half-done stop stays current', () {
      expect(deriveCurrentNode(path, PathProgress(const {100: 1, 110: 1}))?.id,
          11);
    });

    test('the first unfinished stop wins, even if a later one is done', () {
      expect(deriveCurrentNode(path, PathProgress(const {120: 1}))?.id, 10);
    });

    test('stops without items are passed over', () {
      final withEmpty = _path([
        _node(10, 0, const []),
        _node(11, 1, const [QuotePathItem(id: 110, text: 'a')]),
      ]);
      expect(deriveCurrentNode(withEmpty, PathProgress.empty)?.id, 11);
    });

    test('null once the whole path is done', () {
      expect(
        deriveCurrentNode(path, PathProgress(const {100: 1, 110: 2, 120: 1})),
        isNull,
      );
    });
  });

  group('pickSessionItemToCredit', () {
    final path = _path([
      _node(10, 0, const [
        SessionPathItem(id: 100, trainingSessionId: 7, repeatCount: 1),
      ]),
      _node(11, 1, const [
        SessionPathItem(id: 110, trainingSessionId: 8, repeatCount: 1),
        SessionPathItem(id: 111, trainingSessionId: 7, repeatCount: 2),
      ]),
    ]);

    test('credits the first unfinished item for that session, in path order',
        () {
      expect(pickSessionItemToCredit(path, PathProgress.empty, 7)?.id, 100);
    });

    test('skips items already done enough times', () {
      expect(pickSessionItemToCredit(path, PathProgress(const {100: 1}), 7)?.id,
          111);
    });

    test('keeps crediting an item until its repeat count is reached', () {
      expect(
        pickSessionItemToCredit(path, PathProgress(const {100: 1, 111: 1}), 7)
            ?.id,
        111,
      );
    });

    test('null when the session is not on the path', () {
      expect(pickSessionItemToCredit(path, PathProgress.empty, 99), isNull);
    });

    test('null when every item for that session is done', () {
      expect(
        pickSessionItemToCredit(path, PathProgress(const {100: 1, 111: 2}), 7),
        isNull,
      );
    });
  });
}
