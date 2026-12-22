import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/repositories_impl/dynamic_session_repository.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_plans.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_learnt_exercises_repository.dart';
import '../../../fakes/fake_progression.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/ladder_seed.dart';

void main() {
  Future<Set<String>> audioTier({Set<int> learnt = const {}}) async {
    final plans = await buildSessionDownloadPlans(
      sessionId: 5,
      sessionRepository: DynamicSessionRepository(
        stored: FakeTrainingSessionRepository(buildLadderSnapshot()),
        ladders: FakeProgressionRepository([pushUpLadder]),
        runs: FakeSessionRunRepository(),
        learnt: FakeLearntExercisesRepository(learntIds: {...learnt}),
        enabled: true,
      ),
      audioCatalogRepository: FakeAudioCatalogRepository(),
    );
    return plans[DownloadTier.audio]!.urls;
  }

  test('the smallest download has the Learn video and the next level',
      () async {
    expect(await audioTier(), {
      'https://example.com/warm.mp3',
      'https://example.com/wall.mp3',
      'https://example.com/neck.mp3',
      'https://example.com/incline.mp3',
      'https://example.com/wall-learn.mp4',
    });
  });

  test('once learnt, the video is no longer needed', () async {
    expect(await audioTier(learnt: {201}),
        isNot(contains('https://example.com/wall-learn.mp4')));
  });
}
