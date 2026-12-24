import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/usecases/path/record_session_on_path.dart';

import '../../../fakes/fake_path_progress_repository.dart';
import '../../../fakes/fake_path_repository.dart';

const _path = PathDetail(id: 1, name: 'Main Path', nodes: [
  PathNode(
    id: 10,
    kind: PathNodeKind.godar,
    position: 0,
    title: 'Pre-entry',
    items: [SessionPathItem(id: 100, trainingSessionId: 7, repeatCount: 2)],
  ),
]);

void main() {
  test('a finished session adds one to its path item', () async {
    final progress = FakePathProgressRepository();
    final record = RecordSessionOnPath(
      pathRepository: FakePathRepository(_path),
      progressRepository: progress,
    );

    final credited = await record(7);
    await record(7);

    expect(credited?.id, 100);
    expect(progress.counts[100], 2);
  });

  test('counts on top of progress from another device', () async {
    final progress = FakePathProgressRepository(serverCounts: {100: 1});
    final record = RecordSessionOnPath(
      pathRepository: FakePathRepository(_path),
      progressRepository: progress,
    );

    await record(7);

    expect(progress.counts[100], 2);
  });

  test('stops counting once the item is done', () async {
    final progress = FakePathProgressRepository(counts: {100: 2});
    final record = RecordSessionOnPath(
      pathRepository: FakePathRepository(_path),
      progressRepository: progress,
    );

    expect(await record(7), isNull);
    expect(progress.counts[100], 2);
  });

  test('a session that is not on the path changes nothing', () async {
    final progress = FakePathProgressRepository();
    final record = RecordSessionOnPath(
      pathRepository: FakePathRepository(_path),
      progressRepository: progress,
    );

    expect(await record(99), isNull);
    expect(progress.counts, isEmpty);
  });
}
