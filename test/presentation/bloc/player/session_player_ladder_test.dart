import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/progression/ladder_set.dart';
import 'package:pahlevani/presentation/bloc/player/player_mode.dart';
import 'package:pahlevani/presentation/bloc/player/session_player_cubit.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_audio_player_service.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_exercises_repository.dart';
import '../../../fakes/fake_player_notification_service.dart';
import '../../../fakes/fake_progression.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/ladder_seed.dart';

class _Downloads extends FakeDownloadRepository {
  bool learnVideoOnDevice = true;

  @override
  Future<String?> getLocalVideoPath(String videoUrl) async =>
      learnVideoOnDevice ? '/cache/learn.mp4' : null;
}

void main() {
  late FakeAudioPlayerService audio;
  late FakeLearntExercisesRepository learnt;
  late FakeSessionRunRepository runs;
  late _Downloads downloads;

  setUp(() {
    audio = FakeAudioPlayerService();
    learnt = FakeLearntExercisesRepository();
    runs = FakeSessionRunRepository();
    downloads = _Downloads();
  });

  Future<SessionPlayerCubit> start(
      [PlayerMode mode = PlayerMode.learning]) async {
    final cubit = SessionPlayerCubit(
      trainingSession: pushUpSession,
      mode: mode,
      audioPlayerService: audio,
      downloadRepository: downloads,
      sessionRepository: DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(buildLadderSnapshot()),
        ladders: FakeProgressionRepository([pushUpLadder]),
        runs: runs,
        learnt: learnt,
        enabled: true,
      ),
      audioCatalogRepository: FakeAudioCatalogRepository(),
      learntExercisesRepository: learnt,
      notificationService: FakePlayerNotificationService(),
      repLogging: true,
    );
    addTearDown(cubit.close);
    await cubit.loadTracks();
    return cubit;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('Learn plays between two moves and then goes straight on', () async {
    final cubit = await start();
    cubit.next();
    await settle();
    final state = cubit.state;
    expect(state, isA<PlayerLearning>());
    expect((state as PlayerLearning).video, '/cache/learn.mp4');
    expect(audio.stopped, isTrue, reason: 'only the video makes sound');

    await cubit.finishLearning(skipped: false);
    expect(learnt.learntIds, {201});
    expect(cubit.state.playingIndex, 2);
    expect(cubit.state.isPlaying, isTrue);
  });

  test('skipping marks it learnt too, and it is gone next time', () async {
    final cubit = await start();
    cubit.next();
    await settle();
    cubit.next(); // e.g. from the headphones
    await settle();
    expect(cubit.state.playingIndex, 2);
    expect(learnt.learntIds, {201});
    expect((await start()).state.tracks, hasLength(4));
  });

  test('a double tap on Skip skips only the video', () async {
    final cubit = await start();
    cubit.next();
    await settle();
    await Future.wait([
      cubit.finishLearning(skipped: true),
      cubit.finishLearning(skipped: true),
    ]);
    await settle();
    expect(cubit.state.playingIndex, 2);
  });

  test('from Learn, previous returns to the move before', () async {
    final cubit = await start();
    cubit.next();
    await settle();
    await cubit.prev();
    await settle();
    expect(cubit.state, isA<PlayerReady>());
    expect(cubit.state.playingIndex, 0);
  });

  test('athlete mode has no Learn item', () async {
    final cubit = await start(PlayerMode.athlete);
    expect([for (final t in cubit.state.tracks) t.title],
        ['Warm-up', 'Wall push-up', 'Neck work', 'Wall push-up']);
  });

  test('a missing Learn video asks for the download', () async {
    downloads.learnVideoOnDevice = false;
    expect((await start()).state, isA<PlayerNeedsDownload>());
  });

  test('a ladder set starts without the learning card, even a new exercise',
      () async {
    learnt.learntIds.add(201);
    runs.runs.add(ladderRun([50, 50, 50], [50, 50, 50]));
    final cubit = await start();
    cubit.next();
    await settle();
    expect(cubit.exerciseAt(1)!.id, 202);
    expect(cubit.shouldPromptLearningMode, isFalse);
    expect(cubit.state.isPlaying, isTrue);
  });

  test('remembers how far each set got; an unplayed set is 0', () async {
    learnt.learntIds.add(201);
    final cubit = await start();
    cubit.next(); // to set 1
    await settle();
    // One rep a second: after 12.5 s, 12 reps are done and the 13th runs.
    audio.emitDuration(const Duration(seconds: 1));
    await settle();
    await cubit.seekTo(const Duration(milliseconds: 12500));
    await settle();
    cubit.next(); // cut short; ladder sets don't open the Rep log
    await settle();
    expect(cubit.state, isA<PlayerReady>());
    expect(cubit.state.playingIndex, 2);
    const set1 = LadderSet(
        index: 1,
        exerciseId: 201,
        exerciseName: 'Wall push-up',
        progressionId: 7,
        levelId: 71,
        target: 30,
        reached: 12);
    expect(cubit.ladderSets.first, set1);
    expect(cubit.ladderSets, hasLength(2));
    expect(cubit.ladderSets.last.reached, 0);
  });

  test('Zoorkhaneh mode has nothing to confirm', () async {
    expect((await start(PlayerMode.zoorkhaneh)).ladderSets, isEmpty);
  });
}
