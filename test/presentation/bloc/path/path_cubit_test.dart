import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';

import '../../../fakes/fake_path_progress_repository.dart';
import '../../../fakes/fake_path_repository.dart';

PathDetail _buildPath() => const PathDetail(
      id: 1,
      name: 'Main Path',
      nodes: [
        PathNode(
          id: 10,
          kind: PathNodeKind.godar,
          position: 0,
          title: 'Godar One',
          items: [
            QuotePathItem(id: 100, text: 'Quote'),
            QuotePathItem(id: 101, text: 'Quote 2'),
          ],
        ),
        PathNode(
          id: 11,
          kind: PathNodeKind.milestone,
          position: 1,
          title: 'Khan One',
          items: [
            SessionPathItem(id: 110, trainingSessionId: 7, repeatCount: 2),
          ],
        ),
      ],
    );

PathUiModel _ui(PathCubit cubit) => (cubit.state as PathLoaded).uiModel;

void main() {
  group('PathCubit.initialize', () {
    test('loads the cached path and progress, emits Loaded', () async {
      final repo = FakePathRepository(_buildPath());
      final progressRepo = FakePathProgressRepository(counts: {100: 1});
      final cubit =
          PathCubit(pathRepository: repo, progressRepository: progressRepo);
      addTearDown(cubit.close);

      await cubit.initialize();

      final uiModel = _ui(cubit);
      expect(uiModel.path?.nodes, hasLength(2));
      expect(uiModel.progress, PathProgress(const {100: 1}));
      expect(uiModel.nodeStatuses[10], PathNodeStatus.inProgress);
    });

    test('a new user is on node 0', () async {
      final cubit = PathCubit(
        pathRepository: FakePathRepository(_buildPath()),
        progressRepository: FakePathProgressRepository(),
      );
      addTearDown(cubit.close);

      await cubit.initialize();

      expect(_ui(cubit).currentNodeId, 10);
    });

    test('background sync brings the server progress and re-emits', () async {
      final repo = FakePathRepository(_buildPath());
      final progressRepo =
          FakePathProgressRepository(serverCounts: {100: 1, 101: 1});
      final cubit =
          PathCubit(pathRepository: repo, progressRepository: progressRepo);
      addTearDown(cubit.close);

      await cubit.initialize();
      await Future<void>.delayed(Duration.zero);

      expect(repo.syncFromRemoteCallCount, 1);
      expect(progressRepo.syncCallCount, 1);
      expect(_ui(cubit).nodeStatuses[10], PathNodeStatus.done);
      expect(_ui(cubit).currentNodeId, 11);
    });

    test('emits Error with a usable uiModel when the repository throws',
        () async {
      final repo = _ThrowingPathRepository();
      final progressRepo = FakePathProgressRepository();
      final cubit =
          PathCubit(pathRepository: repo, progressRepository: progressRepo);
      addTearDown(cubit.close);

      await cubit.initialize();

      expect(cubit.state, isA<PathError>());
      expect((cubit.state as PathError).uiModel.path, isNull);
    });
  });

  group('PathCubit.toggleItemDone', () {
    test('marks an item done, saves it and updates the node status', () async {
      final progressRepo = FakePathProgressRepository();
      final cubit = PathCubit(
        pathRepository: FakePathRepository(_buildPath()),
        progressRepository: progressRepo,
      );
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);

      expect(_ui(cubit).progress.doneCount(100), 1);
      expect(progressRepo.counts[100], 1);
      expect(_ui(cubit).nodeStatuses[10], PathNodeStatus.inProgress);
    });

    test('toggling twice marks it done then not-done again', () async {
      final progressRepo = FakePathProgressRepository();
      final cubit = PathCubit(
        pathRepository: FakePathRepository(_buildPath()),
        progressRepository: progressRepo,
      );
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);
      await cubit.toggleItemDone(100);

      expect(_ui(cubit).progress.doneCount(100), 0);
      expect(progressRepo.counts[100], 0);
    });

    test('finishing every item of node 0 moves the marker to the next stop',
        () async {
      final cubit = PathCubit(
        pathRepository: FakePathRepository(_buildPath()),
        progressRepository: FakePathProgressRepository(),
      );
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);
      await cubit.toggleItemDone(101);

      expect(_ui(cubit).nodeStatuses[10], PathNodeStatus.done);
      expect(_ui(cubit).currentNodeId, 11);
    });
  });

  test('reloadProgress picks up a count saved elsewhere (a finished session)',
      () async {
    final progressRepo = FakePathProgressRepository();
    final cubit = PathCubit(
      pathRepository: FakePathRepository(_buildPath()),
      progressRepository: progressRepo,
    );
    addTearDown(cubit.close);
    await cubit.initialize();

    await progressRepo.setDoneCount(110, 1);
    await cubit.reloadProgress();

    expect(_ui(cubit).progress.doneCount(110), 1);
    expect(_ui(cubit).nodeStatuses[11], PathNodeStatus.inProgress);
  });
}

class _ThrowingPathRepository extends FakePathRepository {
  _ThrowingPathRepository() : super(_buildPath());

  @override
  Future<PathDetail> getPath({bool refresh = false}) async {
    throw Exception('boom');
  }

  @override
  Future<PathDetail> syncFromRemote() async {
    throw Exception('boom');
  }
}
