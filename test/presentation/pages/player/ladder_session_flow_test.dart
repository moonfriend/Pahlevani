import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';
import 'package:pahlevani/domain/repositories/tracking/training_history_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/services/audio_player_service.dart';
import 'package:pahlevani/domain/services/player_notification_service.dart';
import 'package:pahlevani/presentation/bloc/audio_catalog/audio_catalog_cubit.dart';
import 'package:pahlevani/presentation/bloc/player/player_mode.dart';
import 'package:pahlevani/presentation/bloc/player/session_player_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/player/training_session_player_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/complete_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/confirm_reps_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/session_preview_page.dart';
import 'package:pahlevani/presentation/widgets/player/learn_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_audio_player_service.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_player_notification_service.dart';
import '../../../fakes/fake_progression.dart';
import '../../../fakes/fake_training_history_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/fake_video_player_platform.dart';
import '../../../fakes/fake_wakelock_plus_platform.dart';
import '../../../fakes/ladder_seed.dart';

class _Downloads extends FakeDownloadRepository {
  @override
  Future<String?> getLocalVideoPath(String videoUrl) async =>
      '/cache/${videoUrl.split('/').last}';
}

void main() {
  late FakeSessionRunRepository runs;
  late FakeLearntMovementsRepository learnt;
  late FakeTrainingHistoryRepository history;
  late FakeVideoPlayerPlatform video;
  late DynamicSessionRepository sessions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await getIt.reset();
    runs = FakeSessionRunRepository();
    learnt = FakeLearntMovementsRepository(learntIds: {201});
    history = FakeTrainingHistoryRepository();
    video = FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = video;
    wakelockPlusPlatformInstance = FakeWakelockPlusPlatform();
    sessions = DynamicSessionRepository(
      stored: FakeTrainingSessionRepository(buildLadderSnapshot()),
      ladders: FakeProgressionRepository([pushUpLadder]),
      runs: runs,
      learnt: learnt,
      enabled: true,
    );
    getIt
      ..registerFactory<AudioPlayerService>(() => FakeAudioPlayerService())
      ..registerSingleton<DownloadRepository>(_Downloads())
      ..registerSingleton<TrainingSessionRepository>(sessions)
      ..registerSingleton<PlayerNotificationService>(
          FakePlayerNotificationService())
      ..registerSingleton<TrainingHistoryRepository>(history)
      ..registerSingleton<AudioCatalogRepository>(FakeAudioCatalogRepository())
      ..registerSingleton<LearntMovementsRepository>(learnt)
      ..registerSingleton<SessionRunRepository>(runs);
  });
  tearDown(() => getIt.reset());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void useSize(WidgetTester tester, Size size) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<SessionPlayerCubit> open(WidgetTester tester,
      {PlayerMode mode = PlayerMode.learning,
      Size size = const Size(390, 844)}) async {
    useSize(tester, size);
    await tester.pumpWidget(MaterialApp(
      theme: PahlevaniTheme.dark(),
      home: AudioPlayerPage(trainingSession: pushUpSession, mode: mode),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await settle(tester);
    return tester
        .element(
            find.byType(BlocConsumer<SessionPlayerCubit, SessionPlayerState>))
        .read<SessionPlayerCubit>();
  }

  /// Skips through every remaining move to the end.
  Future<void> finish(WidgetTester tester, SessionPlayerCubit cubit) async {
    while (cubit.state is PlayerReady) {
      cubit.next();
      await settle(tester);
    }
  }

  Future<void> add(WidgetTester tester, int set, int times,
      {String button = 'More'}) async {
    final target = find.descendant(
        of: find.byKey(ValueKey('confirm-set-$set')),
        matching: find.byTooltip(button));
    for (var i = 0; i < times; i++) {
      await tester.tap(target);
      await tester.pump();
    }
  }

  testWidgets('the Learn video plays in the player and leads on by itself',
      (tester) async {
    learnt.learntIds.clear();
    final cubit = await open(tester);
    cubit.next();
    await settle(tester);
    expect(find.byType(LearnView), findsOneWidget);
    expect(find.text('LEARN THE MOVE'), findsOneWidget);
    expect(video.sources.last, '/cache/wall-learn.mp4');
    final id = video.created - 1;
    video.sendInitialized(id);
    await settle(tester);
    video.sendCompleted(id);
    await settle(tester);
    expect(find.byType(LearnView), findsNothing);
    expect(cubit.state.playingIndex, 2);
    expect(learnt.learntIds, {201});
  });

  testWidgets('Skip leaves the Learn video', (tester) async {
    learnt.learntIds.clear();
    final cubit = await open(tester);
    cubit.next();
    await settle(tester);
    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(cubit.state.playingIndex, 2);
  });

  testWidgets('confirming the reps stores the run and shows the way to go',
      (tester) async {
    runs.runs.add(ladderRun([42, 42], [42, 42]));
    final cubit = await open(tester);
    await finish(tester, cubit);
    expect(find.byType(ConfirmRepsPage), findsOneWidget);
    expect(find.text('Wall push-up · set 1'), findsOneWidget);
    expect(find.text('Wall push-up · set 2'), findsOneWidget);
    expect(find.text('Target: 47'), findsNWidgets(2));

    await add(tester, 0, 47);
    await add(tester, 1, 48);
    await add(tester, 1, 1, button: 'Fewer');
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(runs.runs, hasLength(2));
    expect([for (final s in runs.runs.last.sets) s.actualReps], [47, 47]);
    expect(find.byType(CompletePage), findsOneWidget);
    expect(find.text('full push-up'), findsOneWidget);
    expect(find.text('1 more session to the next standard'), findsOneWidget);
    expect(await history.getAllCompletions(), hasLength(1));
  });

  testWidgets('skipping the confirmation stores no run, only the day',
      (tester) async {
    await finish(tester, await open(tester));
    await tester.tap(find.text('Skip logging'));
    await settle(tester);
    expect(runs.runs, isEmpty);
    expect(find.byType(CompletePage), findsOneWidget);
    expect(await history.getAllCompletions(), hasLength(1));
  });

  testWidgets('a big failure at a level start asks before going back',
      (tester) async {
    runs.runs.add(ladderRun([50, 50, 50], [50, 50, 50]));
    await finish(tester, await open(tester));
    await tester.tap(find.text('Save')); // 0 of 10 and 0 of 10
    await settle(tester);
    expect(find.text('Go back to the previous level?'), findsOneWidget);
    await tester.tap(find.text('Previous level'));
    await settle(tester);
    expect(runs.runs.last.ladders.single.wentBackALevel, isTrue);
    expect((await sessions.getTrainingSessions()).ladderSteps[7]!.targets,
        [50, 50, 50]);
  });

  testWidgets('a failed save says so and still ends the session',
      (tester) async {
    runs.failSave = true;
    await finish(tester, await open(tester));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text("Couldn't save your reps."), findsOneWidget);
    expect(find.byType(CompletePage), findsOneWidget);
  });

  testWidgets('Zoorkhaneh mode asks nothing', (tester) async {
    await finish(tester, await open(tester, mode: PlayerMode.zoorkhaneh));
    expect(find.byType(ConfirmRepsPage), findsNothing);
    expect(find.byType(CompletePage), findsOneWidget);
  });

  for (final (name, size) in [
    ('a small phone', const Size(320, 568)),
    ('a sideways phone', const Size(740, 360)),
    ('a desktop window', const Size(1400, 900)),
  ]) {
    testWidgets('Learn and confirm fit $name', (tester) async {
      learnt.learntIds.clear();
      final cubit = await open(tester, size: size);
      cubit.next();
      await settle(tester);
      expect(find.byType(LearnView), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await settle(tester);
      await finish(tester, cubit);
      expect(find.byType(ConfirmRepsPage), findsOneWidget);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.byType(CompletePage), findsOneWidget);
    });
  }

  testWidgets('the preview shows today\'s sets, Learn and the goal',
      (tester) async {
    learnt.learntIds.clear();
    useSize(tester, const Size(390, 1400));
    final cubit = TrainingSessionCubit(
      sessionRepository: sessions,
      downloadRepository: _Downloads(),
      audioCatalogRepository: FakeAudioCatalogRepository(),
    );
    addTearDown(cubit.close);
    await cubit.fetchTrainingSessions();
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: cubit),
        BlocProvider(
            create: (_) =>
                AudioCatalogCubit(repository: FakeAudioCatalogRepository())),
      ],
      child: MaterialApp(
        theme: PahlevaniTheme.light(),
        home: SessionPreviewPage(session: pushUpSession),
      ),
    ));
    await settle(tester);
    expect(find.text('Learn: Wall push-up'), findsOneWidget);
    expect(find.text('30 reps'), findsNWidgets(2));
    expect(find.textContaining('4 moves'), findsOneWidget);
    expect(find.text('full push-up'), findsOneWidget);

    // After the workout the preview shows the next session.
    learnt.learntIds.add(201);
    runs.runs.add(ladderRun([30, 30], [30, 30]));
    await cubit.reload();
    await settle(tester);
    expect(find.text('Learn: Wall push-up'), findsNothing);
    expect(find.text('34 reps'), findsOneWidget);
    expect(find.text('33 reps'), findsOneWidget);
  });
}
