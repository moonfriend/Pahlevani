import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/performed_session/played_item.dart';
import 'package:pahlevani/presentation/bloc/player/player_mode.dart';
import 'package:pahlevani/presentation/bloc/player/session_player_cubit.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_audio_player_service.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_player_notification_service.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/skill_seed.dart';

class _Downloads extends FakeDownloadRepository {
  bool learnVideoOnDevice = true;

  @override
  Future<String?> getLocalVideoPath(String videoUrl) async =>
      learnVideoOnDevice ? '/cache/learn.mp4' : null;
}

void main() {
  late FakeAudioPlayerService audio;
  late FakeLearntMovementsRepository learnt;
  late FakePerformedSessionRepository log;
  late _Downloads downloads;

  setUp(() {
    audio = FakeAudioPlayerService();
    learnt = FakeLearntMovementsRepository();
    log = FakePerformedSessionRepository();
    downloads = _Downloads();
  });

  Future<SessionPlayerCubit> start(
      [PlayerMode mode = PlayerMode.learning, bool repLogging = true]) async {
    final cubit = SessionPlayerCubit(
      trainingSession: pushUpSession,
      mode: mode,
      audioPlayerService: audio,
      downloadRepository: downloads,
      sessionRepository: DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(buildSkillSnapshot()),
        skills: FakeSkillRepository([pushUpSkill]),
        performed: log,
        learnt: learnt,
        enabled: true,
      ),
      audioCatalogRepository: FakeAudioCatalogRepository(),
      learntMovementsRepository: learnt,
      notificationService: FakePlayerNotificationService(),
      repLogging: repLogging,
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

  test('a skill set starts without the learning card, even a new movement',
      () async {
    learnt.learntIds.add(201);
    log.sessions.add(performed([50, 50, 50], [50, 50, 50]));
    final cubit = await start();
    cubit.next();
    await settle();
    expect(cubit.movementAt(1)!.id, 202);
    expect(cubit.shouldPromptLearningMode, isFalse);
    expect(cubit.state.isPlaying, isTrue);
  });

  test('remembers how far each item got; an unplayed one is 0', () async {
    learnt.learntIds.add(201);
    final cubit = await start();
    cubit.next(); // to set 1
    await settle();
    // One rep a second: after 12.5 s, 12 reps are done and the 13th runs.
    audio.emitDuration(const Duration(seconds: 1));
    await settle();
    await cubit.seekTo(const Duration(milliseconds: 12500));
    await settle();
    cubit.next(); // cut short; skill sets don't open the Rep log
    await settle();
    expect(cubit.state, isA<PlayerReady>());
    expect(cubit.state.playingIndex, 2);
    expect(cubit.playedItems, const [
      PlayedItem(
          index: 0,
          movementId: 203,
          movementName: 'Warm-up',
          asked: 2,
          done: 0),
      PlayedItem(
          index: 1,
          movementId: 201,
          movementName: 'Wall push-up',
          skillLevelId: 71,
          asked: 30,
          done: 12,
          needsConfirming: true),
      PlayedItem(
          index: 2,
          movementId: 204,
          movementName: 'Neck work',
          asked: 2,
          done: 0),
      PlayedItem(
          index: 3,
          movementId: 201,
          movementName: 'Wall push-up',
          skillLevelId: 71,
          asked: 30,
          done: 0,
          needsConfirming: true),
    ]);
  });

  test('in the middle of a move, what is done so far is in there', () async {
    learnt.learntIds.add(201);
    final cubit = await start();
    expect(cubit.hasUnsavedWork, isFalse, reason: 'nothing done yet');
    cubit.next();
    await settle();
    audio.emitDuration(const Duration(seconds: 1));
    await settle();
    await cubit.seekTo(const Duration(milliseconds: 5500));
    await settle();
    expect(cubit.playedItems[1].done, 5);
    expect(cubit.hasUnsavedWork, isTrue);
  });

  test('a Learn video is 1 when watched, 0 when skipped', () async {
    for (final (skipped, done) in [(false, 1), (true, 0)]) {
      learnt.learntIds.clear();
      final cubit = await start();
      cubit.next();
      await settle();
      await cubit.finishLearning(skipped: skipped);
      final learn = cubit.playedItems[1];
      expect((learn.asked, learn.done), (1, done));
      expect(learn.needsConfirming, isFalse);
    }
  });

  test('Zoorkhaneh mode has nothing to keep', () async {
    final cubit = await start(PlayerMode.zoorkhaneh);
    expect(cubit.playedItems, isEmpty);
    expect(cubit.hasUnsavedWork, isFalse);
  });
}
