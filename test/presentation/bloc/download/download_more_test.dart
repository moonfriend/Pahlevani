import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/repositories/download_preferences_repository.dart';
import 'package:pahlevani/domain/repositories/media_size_repository.dart';
import 'package:pahlevani/presentation/bloc/download/media_download_cubit.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_level_cubit.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';

import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';
import 'media_download_cubit_test.dart'
    show snapshot, catalog, sizes, audioUrl, otherPackUrl, posterUrl, videoUrl;

class _Sizes implements MediaSizeRepository {
  @override
  Future<Map<String, int>> sizesFor(Set<String> urls) async =>
      {for (final u in urls) u: sizes[u] ?? 0};
}

class _Prefs implements DownloadPreferencesRepository {
  DownloadTier? tier;
  @override
  Future<DownloadTier?> getPreferredTier() async => tier;
  @override
  Future<void> setPreferredTier(DownloadTier t) async => tier = t;
}

/// "Download more": a session downloaded as audio only must still offer
/// its videos later (the athlete changed their mind).
void main() {
  late FakeDownloadRepository downloads;
  late _Prefs prefs;
  const audioOnly = {audioUrl, otherPackUrl, posterUrl};

  setUp(() {
    downloads = FakeDownloadRepository();
    prefs = _Prefs()..tier = DownloadTier.audio;
  });

  MediaDownloadCubit cubit({bool offerMore = false}) => MediaDownloadCubit(
        target: const SessionDownloadTarget(1),
        offerMore: offerMore,
        sessionRepository: FakeTrainingSessionRepository(snapshot),
        audioCatalogRepository: catalog,
        mediaSizeRepository: _Sizes(),
        downloadRepository: downloads,
        preferences: prefs,
      );

  SessionDownloadLevelCubit levelCubit() => SessionDownloadLevelCubit(
        sessionId: 1,
        sessionRepository: FakeTrainingSessionRepository(snapshot),
        audioCatalogRepository: catalog,
        downloadRepository: downloads,
      );

  group('download window in "download more" mode', () {
    test('audio on the device → asks, offering only the bigger tiers',
        () async {
      downloads.localUrls = audioOnly;
      final c = cubit(offerMore: true);
      addTearDown(c.close);
      await c.load();

      final s = c.state as MediaDownloadReady;
      expect(s.tiers, [DownloadTier.followAlong, DownloadTier.educational]);
      expect(s.selectedTier, DownloadTier.followAlong);
      expect(s.isFirstChoice, isFalse);
    });

    test('without it, the same state closes at once (as before)', () async {
      downloads.localUrls = audioOnly;
      final c = cubit();
      addTearDown(c.close);
      await c.load();
      expect(c.state, isA<MediaDownloadDone>());
    });

    test('everything on the device → nothing more to offer', () async {
      downloads.localUrls = sizes.keys.toSet();
      final c = cubit(offerMore: true);
      addTearDown(c.close);
      await c.load();
      expect(c.state, isA<MediaDownloadDone>());
    });
  });

  group('what the preview shows', () {
    test('audio only → audio on the device, follow-along next', () async {
      downloads.localUrls = audioOnly;
      final c = levelCubit();
      addTearDown(c.close);
      await c.load();
      expect(
          c.state,
          const SessionDownloadLevel(
              onDevice: DownloadTier.audio, next: DownloadTier.followAlong));
    });

    test('follow-along → educational next', () async {
      downloads.localUrls = {...audioOnly, videoUrl};
      final c = levelCubit();
      addTearDown(c.close);
      await c.load();
      expect(c.state.next, DownloadTier.educational);
    });

    test('everything → nothing next', () async {
      downloads.localUrls = sizes.keys.toSet();
      final c = levelCubit();
      addTearDown(c.close);
      await c.load();
      expect(c.state.onDevice, DownloadTier.educational);
      expect(c.state.next, isNull);
    });

    test('nothing yet → nothing on the device (Start asks as before)',
        () async {
      final c = levelCubit();
      addTearDown(c.close);
      await c.load();
      expect(c.state.onDevice, isNull);
    });
  });
}
