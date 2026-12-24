import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/repositories/path/path_progress_repository.dart';
import 'package:pahlevani/domain/repositories/path_repository.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';

import '../../../fakes/fake_path_progress_repository.dart';
import '../../../fakes/fake_path_repository.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/skill_seed.dart';
import '../../../fakes/test_seed_data.dart';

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

PathCubit _cubit(PathRepository path, PathProgressRepository progress,
        [FakePerformedSessionRepository? performedSessions]) =>
    PathCubit(
      pathRepository: path,
      progressRepository: progress,
      performedSessions: performedSessions ?? FakePerformedSessionRepository(),
      sessions: FakeTrainingSessionRepository(buildTestSnapshot()),
    );

PathUiModel _ui(PathCubit cubit) => (cubit.state as PathLoaded).uiModel;

void main() {
  group('PathCubit.initialize', () {
    test('loads the cached path and progress, emits Loaded', () async {
      final repo = FakePathRepository(_buildPath());
      final progressRepo = FakePathProgressRepository(counts: {100: 1});
      final cubit = _cubit(repo, progressRepo);
      addTearDown(cubit.close);

      await cubit.initialize();

      final uiModel = _ui(cubit);
      expect(uiModel.path?.nodes, hasLength(2));
      expect(uiModel.progress.doneCounts, {100: 1});
      expect(uiModel.nodeStatuses[10], PathNodeStatus.inProgress);
    });

    test('a new user is on node 0', () async {
      final cubit = _cubit(
          FakePathRepository(_buildPath()), FakePathProgressRepository());
      addTearDown(cubit.close);

      await cubit.initialize();

      expect(_ui(cubit).currentNodeId, 10);
    });

    test('background sync brings the server progress and re-emits', () async {
      final repo = FakePathRepository(_buildPath());
      final progressRepo =
          FakePathProgressRepository(serverCounts: {100: 1, 101: 1});
      final cubit = _cubit(repo, progressRepo);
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
      final cubit = _cubit(repo, progressRepo);
      addTearDown(cubit.close);

      await cubit.initialize();

      expect(cubit.state, isA<PathError>());
      expect((cubit.state as PathError).uiModel.path, isNull);
    });
  });

  group('PathCubit.toggleItemDone', () {
    test('marks an item done, saves it and updates the node status', () async {
      final progressRepo = FakePathProgressRepository();
      final cubit = _cubit(FakePathRepository(_buildPath()), progressRepo);
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);

      expect(_ui(cubit).progress.doneCount(100), 1);
      expect(progressRepo.counts[100], 1);
      expect(_ui(cubit).nodeStatuses[10], PathNodeStatus.inProgress);
    });

    test('toggling twice marks it done then not-done again', () async {
      final progressRepo = FakePathProgressRepository();
      final cubit = _cubit(FakePathRepository(_buildPath()), progressRepo);
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);
      await cubit.toggleItemDone(100);

      expect(_ui(cubit).progress.doneCount(100), 0);
      expect(progressRepo.counts[100], 0);
    });

    test('finishing every item of node 0 moves the marker to the next stop',
        () async {
      final cubit = _cubit(
          FakePathRepository(_buildPath()), FakePathProgressRepository());
      addTearDown(cubit.close);
      await cubit.initialize();

      await cubit.toggleItemDone(100);
      await cubit.toggleItemDone(101);

      expect(_ui(cubit).nodeStatuses[10], PathNodeStatus.done);
      expect(_ui(cubit).currentNodeId, 11);
    });
  });

  group('classes, from the performed sessions', () {
    PerformedSession done(
            {int? node = 11, bool completed = true, int day = 1}) =>
        performed([10], [10],
            session: 7,
            node: node,
            completed: completed,
            at: DateTime(2026, 12, day));

    Future<PathCubit> open(FakePerformedSessionRepository log) async {
      final cubit = _cubit(
          FakePathRepository(_buildPath()), FakePathProgressRepository(), log);
      addTearDown(cubit.close);
      await cubit.initialize();
      return cubit;
    }

    test('reloadProgress picks up a session just finished', () async {
      final log = FakePerformedSessionRepository();
      final cubit = await open(log);
      expect(_ui(cubit).nodeStatuses[11], PathNodeStatus.notStarted);

      await log.save(done());
      await cubit.reloadProgress();
      expect(_ui(cubit).progress.classes[110]!.timesDone, 1);
      expect(_ui(cubit).nodeStatuses[11], PathNodeStatus.inProgress);

      await log.save(done(day: 2));
      await cubit.reloadProgress();
      expect(_ui(cubit).nodeStatuses[11], PathNodeStatus.done);
    });

    test('from Home, from another stop or left in the middle: not counted',
        () async {
      final cubit = await open(FakePerformedSessionRepository([
        done(node: null),
        done(node: 10, day: 2),
        done(completed: false, day: 3),
      ]));
      expect(_ui(cubit).progress.classes[110]!.timesDone, 0);
    });

    test('those of another device arrive with the background sync', () async {
      final log = FakePerformedSessionRepository()..onServer.add(done());
      final cubit = await open(log);
      await pumpEventQueue();
      expect(_ui(cubit).progress.classes[110]!.timesDone, 1);
    });

    test('ticking a quote leaves them alone', () async {
      final cubit = await open(FakePerformedSessionRepository([done()]));
      await cubit.toggleItemDone(100);
      expect(_ui(cubit).progress.classes[110]!.timesDone, 1);
    });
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
