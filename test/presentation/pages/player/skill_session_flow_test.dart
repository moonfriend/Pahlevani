import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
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
import 'package:pahlevani/presentation/widgets/player/kashi/move_list_drawer.dart';
import 'package:pahlevani/presentation/widgets/player/learn_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_audio_player_service.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_player_notification_service.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_history_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/fake_video_player_platform.dart';
import '../../../fakes/fake_wakelock_plus_platform.dart';
import '../../../fakes/skill_seed.dart';

class _Downloads extends FakeDownloadRepository {
  @override
  Future<String?> getLocalVideoPath(String videoUrl) async =>
      '/cache/${videoUrl.split('/').last}';
}

/// The stored sessions, which a test may swap.
class _Stored extends FakeTrainingSessionRepository {
  _Stored(this._current) : super(_current());

  final DomainSnapshot Function() _current;

  @override
  Future<DomainSnapshot> getTrainingSessions({bool refresh = false}) async =>
      _current();
}

/// Warm-up and neck work, without a skill.
DomainSnapshot _plainSession({bool counted = false}) {
  final full = buildSkillSnapshot();
  TrainingItem item(int position, int movementId, {bool tracked = false}) =>
      TrainingItem(
          id: position,
          sessionId: 5,
          movementId: movementId,
          position: position,
          prescription: const RepsPresc(2),
          isTracked: tracked);
  return DomainSnapshot(
    sessionsById: full.sessionsById,
    itemsBySessionId: {
      5: [item(1, 203), item(2, 204, tracked: counted)]
    },
    movementsById: full.movementsById,
  );
}

void main() {
  late FakePerformedSessionRepository log;
  late FakeLearntMovementsRepository learnt;
  late FakeTrainingHistoryRepository history;
  late FakeVideoPlayerPlatform video;
  late DynamicSessionRepository sessions;

  late DomainSnapshot snapshot;
  late FakeAudioPlayerService audio;

  setUp(() async {
    snapshot = buildSkillSnapshot();
    audio = FakeAudioPlayerService();
    SharedPreferences.setMockInitialValues({});
    await getIt.reset();
    log = FakePerformedSessionRepository();
    learnt = FakeLearntMovementsRepository(learntIds: {201});
    history = FakeTrainingHistoryRepository();
    video = FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = video;
    wakelockPlusPlatformInstance = FakeWakelockPlusPlatform();
    sessions = DynamicSessionRepository(
      stored: _Stored(() => snapshot),
      skills: FakeSkillRepository([pushUpSkill]),
      performed: log,
      learnt: learnt,
      enabled: true,
    );
    getIt
      ..registerFactory<AudioPlayerService>(() => audio)
      ..registerSingleton<DownloadRepository>(_Downloads())
      ..registerSingleton<TrainingSessionRepository>(sessions)
      ..registerSingleton<PlayerNotificationService>(
          FakePlayerNotificationService())
      ..registerSingleton<TrainingHistoryRepository>(history)
      ..registerSingleton<AudioCatalogRepository>(FakeAudioCatalogRepository())
      ..registerSingleton<LearntMovementsRepository>(learnt)
      ..registerSingleton<PerformedSessionRepository>(log);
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

  SessionPlayerCubit cubitOf(WidgetTester tester) => tester
      .element(
          find.byType(BlocConsumer<SessionPlayerCubit, SessionPlayerState>))
      .read<SessionPlayerCubit>();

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
    return cubitOf(tester);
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

  testWidgets('confirming the reps saves the session and shows the way to go',
      (tester) async {
    log.sessions.add(performed([42, 42], [42, 42]));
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

    expect(log.sessions, hasLength(2));
    final saved = log.sessions.last;
    expect([for (final i in saved.items) (i.movementId, i.asked, i.done)],
        [(203, 2, 0), (201, 47, 47), (204, 2, 0), (201, 47, 47)]);
    expect(saved.isCompleted, isTrue);
    expect(saved.pathNodeId, isNull);
    expect(find.byType(CompletePage), findsOneWidget);
    expect(find.text('full push-up'), findsOneWidget);
    expect(find.text('1 more session to the next standard'), findsOneWidget);
    expect(await history.getAllCompletions(), hasLength(1));
  });

  testWidgets('leaving the confirmation keeps what the player counted',
      (tester) async {
    await finish(tester, await open(tester));
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(log.sessions.single.isCompleted, isTrue);
    expect([for (final i in log.sessions.single.items) i.done], [0, 0, 0, 0]);
    expect(find.byType(CompletePage), findsOneWidget);
    expect(await history.getAllCompletions(), hasLength(1));
  });

  testWidgets('a session of plain moves is saved without asking',
      (tester) async {
    snapshot = _plainSession();
    await finish(tester, await open(tester, mode: PlayerMode.athlete));
    expect(find.byType(ConfirmRepsPage), findsNothing);
    expect(find.byType(CompletePage), findsOneWidget);
    expect(log.sessions.single.items, hasLength(2));
  });

  testWidgets('a counted move outside a skill is confirmed too',
      (tester) async {
    snapshot = _plainSession(counted: true);
    await finish(tester, await open(tester, mode: PlayerMode.athlete));
    expect(find.byType(ConfirmRepsPage), findsOneWidget);
    expect(find.text('Neck work'), findsOneWidget);
    await add(tester, 0, 3);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(log.sessions.single.items.last.done, 3);
    expect(log.sessions.single.items.last.skillLevelId, isNull);
  });

  group('leaving in the middle', () {
    /// Opens the player over a first screen and does 5 reps of set 1.
    Future<SessionPlayerCubit> openAndDoSome(WidgetTester tester) async {
      useSize(tester, const Size(390, 844));
      await tester.pumpWidget(MaterialApp(
        theme: PahlevaniTheme.dark(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => AudioPlayerPage(
                        trainingSession: pushUpSession,
                        mode: PlayerMode.learning,
                        pathNodeId: 10))),
            child: const Text('Open'),
          ),
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
      await tester.tap(find.text('Open'));
      await settle(tester);
      final cubit = cubitOf(tester);
      cubit.next();
      await settle(tester);
      audio.emitDuration(const Duration(seconds: 1));
      await settle(tester);
      await cubit.seekTo(const Duration(milliseconds: 5500));
      await settle(tester);
      return cubit;
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await settle(tester);
    }

    testWidgets('Save: partly done, with the confirmed reps', (tester) async {
      final cubit = await openAndDoSome(tester);
      await back(tester);
      expect(find.text('Save what you did?'), findsOneWidget);
      expect(cubit.state.isPlaying, isFalse);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.byType(ConfirmRepsPage), findsOneWidget);
      await add(tester, 0, 1);
      await tester.tap(find.text('Save'));
      await settle(tester);

      final saved = log.sessions.single;
      expect(saved.isCompleted, isFalse);
      expect(saved.pathNodeId, 10);
      expect([for (final i in saved.items) i.done], [0, 6, 0, 0]);
      expect(find.text('Open'), findsOneWidget);
      expect(await history.getAllCompletions(), isEmpty);
      expect((await sessions.getTrainingSessions()).skillSteps[7]!.targets,
          [30, 30]);
    });

    testWidgets("Don't save: nothing is kept", (tester) async {
      await openAndDoSome(tester);
      await back(tester);
      await tester.tap(find.text("Don't save"));
      await settle(tester);
      expect(log.sessions, isEmpty);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Back on the question goes on training', (tester) async {
      final cubit = await openAndDoSome(tester);
      await back(tester);
      await back(tester);
      expect(find.text('Save what you did?'), findsNothing);
      expect(find.byType(AudioPlayerPage), findsOneWidget);
      expect(cubit.state.isPlaying, isTrue);
      expect(log.sessions, isEmpty);
    });

    testWidgets('the open move list closes first', (tester) async {
      await openAndDoSome(tester);
      await tester.tap(find.byTooltip('All moves'));
      await settle(tester);
      expect(find.byType(MoveListDrawer), findsOneWidget);
      await back(tester);
      expect(find.byType(MoveListDrawer), findsNothing);
      expect(find.text('Save what you did?'), findsNothing);
      expect(find.byType(AudioPlayerPage), findsOneWidget);
    });

    testWidgets('nothing done yet: leaves without asking', (tester) async {
      final cubit = await openAndDoSome(tester);
      cubit.replay();
      await settle(tester);
      await back(tester);
      expect(find.text('Save what you did?'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  testWidgets('a failed save says so and still ends the session',
      (tester) async {
    log.failSave = true;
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
    log.sessions.add(performed([30, 30], [30, 30]));
    await cubit.reload();
    await settle(tester);
    expect(find.text('Learn: Wall push-up'), findsNothing);
    expect(find.text('34 reps'), findsOneWidget);
    expect(find.text('33 reps'), findsOneWidget);
  });
}
