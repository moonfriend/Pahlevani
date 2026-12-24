import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/repositories/tracking/training_history_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/services/audio_player_service.dart';
import 'package:pahlevani/domain/services/player_notification_service.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';
import 'package:pahlevani/presentation/bloc/audio_catalog/audio_catalog_cubit.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';
import 'package:pahlevani/presentation/bloc/player/session_player_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/path/path_node_detail_page.dart';
import 'package:pahlevani/presentation/pages/path/path_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/complete_page.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_audio_player_service.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_path_progress_repository.dart';
import '../../../fakes/fake_path_repository.dart';
import '../../../fakes/fake_player_notification_service.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_history_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/fake_video_player_platform.dart';
import '../../../fakes/fake_wakelock_plus_platform.dart';
import '../../../fakes/skill_seed.dart';

/// The whole way: a stop on the Path, its class, the player, the confirmed
/// reps, and back to the stop.
void main() {
  const path = PathDetail(id: 1, name: 'Main Path', nodes: [
    PathNode(
        id: 10,
        kind: PathNodeKind.godar,
        position: 0,
        title: 'Godar One',
        items: [
          SessionPathItem(id: 100, trainingSessionId: 5, repeatCount: 2),
        ]),
  ]);

  late FakePerformedSessionRepository log;
  late TrainingSessionCubit sessionCubit;
  late PathCubit pathCubit;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await getIt.reset();
    VideoPlayerPlatform.instance = FakeVideoPlayerPlatform();
    wakelockPlusPlatformInstance = FakeWakelockPlusPlatform();
    log = FakePerformedSessionRepository();
    final learnt = FakeLearntMovementsRepository(learntIds: {201, 202});
    final downloads = FakeDownloadRepository(
        initialStatuses: const {5: DownloadStatus.downloaded});
    final catalog = FakeAudioCatalogRepository();
    final sessions = DynamicSessionRepository(
      stored: FakeTrainingSessionRepository(buildSkillSnapshot()),
      skills: FakeSkillRepository([pushUpSkill]),
      performed: log,
      learnt: learnt,
      enabled: true,
    );
    sessionCubit = TrainingSessionCubit(
      sessionRepository: sessions,
      downloadRepository: downloads,
      audioCatalogRepository: catalog,
    );
    pathCubit = PathCubit(
      pathRepository: FakePathRepository(path),
      progressRepository: FakePathProgressRepository(),
      performedSessions: log,
      sessions: sessions,
    );
    getIt
      ..registerFactory<AudioPlayerService>(() => FakeAudioPlayerService())
      ..registerSingleton<DownloadRepository>(downloads)
      ..registerSingleton<TrainingSessionRepository>(sessions)
      ..registerSingleton<PlayerNotificationService>(
          FakePlayerNotificationService())
      ..registerSingleton<TrainingHistoryRepository>(
          FakeTrainingHistoryRepository())
      ..registerSingleton<AudioCatalogRepository>(catalog)
      ..registerSingleton<AudioCatalogCubit>(
          AudioCatalogCubit(repository: catalog))
      ..registerSingleton<LearntMovementsRepository>(learnt)
      ..registerSingleton<PerformedSessionRepository>(log)
      ..registerSingleton<PathCubit>(pathCubit);
  });
  tearDown(() async {
    await sessionCubit.close();
    await getIt.reset();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> openStop(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await sessionCubit.fetchTrainingSessions();
    await sessionCubit.loadInitialStatuses();
    await tester.pumpWidget(BlocProvider.value(
      value: sessionCubit,
      child: MaterialApp(
        theme: PahlevaniTheme.dark(),
        home: BlocProvider.value(value: pathCubit, child: const PathPage()),
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('path-stop-10')));
    await settle(tester);
    expect(find.byType(PathNodeDetailPage), findsOneWidget);
  }

  /// Plays the class from the stop's list and does every counted rep.
  Future<void> doClass(WidgetTester tester) async {
    await tester.tap(find.textContaining('My first push-up'));
    await settle(tester);
    await tester.tap(find.text('Start the Training'));
    await settle(tester);
    final cubit = tester
        .element(
            find.byType(BlocConsumer<SessionPlayerCubit, SessionPlayerState>))
        .read<SessionPlayerCubit>();
    while (cubit.state is PlayerReady) {
      cubit.next();
      await settle(tester);
    }
    for (final item in cubit.playedItems.where((i) => i.needsConfirming)) {
      final set = item.index == 1 ? 0 : 1;
      final more = find.descendant(
          of: find.byKey(ValueKey('confirm-set-$set')),
          matching: find.byTooltip('More'));
      for (var i = item.done; i < item.asked; i++) {
        await tester.tap(more);
      }
      await tester.pump();
    }
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.byType(CompletePage), findsOneWidget);
  }

  PathNodeStatus status() =>
      (pathCubit.state as PathLoaded).uiModel.nodeStatuses[10]!;

  testWidgets('a class done from a stop counts there', (tester) async {
    await openStop(tester);
    expect(find.textContaining('0 of 2 done'), findsOneWidget);
    await doClass(tester);
    expect(log.sessions.single.pathNodeId, 10);
    expect(status(), PathNodeStatus.inProgress);

    // Back on the stop.
    Navigator.of(tester.element(find.byType(CompletePage)))
        .popUntil((route) => route.isFirst);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('path-stop-10')));
    await settle(tester);
    expect(find.textContaining('1 of 2 done'), findsOneWidget);
    expect(
        find.textContaining('First push-up: 1 of 5 standards'), findsOneWidget);
  });

  testWidgets(
      'often enough but the skill unfinished: still open; the last '
      'standard passes the stop', (tester) async {
    log.sessions.addAll([
      performed([10, 10], [10, 10], level: 72, node: 10),
      performed([18, 18], [18, 18],
          level: 72, node: 10, at: DateTime(2026, 12, 2)),
    ]);
    await openStop(tester);
    expect(find.textContaining('2 of 2 done'), findsOneWidget);
    expect(status(), PathNodeStatus.inProgress);
    await doClass(tester);
    expect(find.text('You reached your goal.'), findsOneWidget);
    expect(status(), PathNodeStatus.done);
  });
}
