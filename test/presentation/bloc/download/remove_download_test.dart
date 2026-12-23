import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/audio_catalog/morshed.dart';
import 'package:pahlevani/domain/entities/audio_catalog/movement_audio_track.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_level_cubit.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';

const _sharedAudio = 'https://cdn/shena.mp3'; // both sessions play it
const _video = 'https://cdn/shena.mp4';
const _poster = 'https://cdn/shena.jpg';
const _ownAudio = 'https://cdn/charkh.mp3'; // in the Morshed's pack
const _ownVideo = 'https://cdn/charkh.mp4'; // only session 1

final _snapshot = buildDomainSnapshotFromDomain(
  sessions: [
    TrainingSession(id: 1, title: 'One', description: '', difficulty: 1),
    TrainingSession(id: 2, title: 'Two', description: '', difficulty: 1),
  ],
  movements: const [
    Movement(
        id: 10,
        name: 'Shena',
        movementTypeId: 4,
        media: MovementMedia(type: 'video', src: _video, poster: _poster)),
    Movement(
        id: 11,
        name: 'Charkh',
        movementTypeId: 5,
        media: MovementMedia(type: 'video', src: _ownVideo)),
  ],
  items: const [
    TrainingItem(
        id: 1,
        sessionId: 1,
        movementId: 10,
        position: 0,
        prescription: RepsPresc(1)),
    TrainingItem(
        id: 2,
        sessionId: 1,
        movementId: 11,
        position: 1,
        prescription: RepsPresc(1)),
    TrainingItem(
        id: 3,
        sessionId: 2,
        movementId: 10,
        position: 0,
        prescription: RepsPresc(1)),
  ],
);

final _catalog = FakeAudioCatalogRepository(
  morsheds: const [Morshed(id: 1, name: 'Ali', isDefault: true)],
  tracks: const [
    MovementAudioTrack(
        id: 1,
        movementTypeId: 4,
        morshedId: 1,
        audioUrl: _sharedAudio,
        repetitionsDefault: 1),
    MovementAudioTrack(
        id: 2,
        movementTypeId: 5,
        morshedId: 1,
        audioUrl: _ownAudio,
        repetitionsDefault: 1),
  ],
);

/// "Remove downloads" on the preview: frees the phone, but never breaks
/// another downloaded session that shares files with this one.
void main() {
  late FakeDownloadRepository downloads;

  SessionDownloadLevelCubit cubit() => SessionDownloadLevelCubit(
        sessionId: 1,
        sessionRepository: FakeTrainingSessionRepository(_snapshot),
        audioCatalogRepository: _catalog,
        downloadRepository: downloads,
        remover: downloads,
      );

  setUp(() {
    downloads = FakeDownloadRepository(initialStatuses: {
      1: DownloadStatus.downloaded,
      2: DownloadStatus.downloaded,
    })
      ..localUrls = {_sharedAudio, _video, _poster, _ownAudio, _ownVideo};
  });

  test('deletes only what no other downloaded session uses', () async {
    final c = cubit();
    addTearDown(c.close);

    await c.remove();

    expect(downloads.removedUrls, {_ownVideo},
        reason: 'session 2 still needs the Morshed pack, video and poster');
    expect(downloads.unmarked, [1]);
  });

  test('a session downloaded alone loses all its files', () async {
    downloads.initialStatuses = {1: DownloadStatus.downloaded};
    final c = cubit();
    addTearDown(c.close);

    await c.remove();

    expect(downloads.removedUrls,
        {_sharedAudio, _video, _poster, _ownAudio, _ownVideo});
  });

  test('afterwards nothing of it is on the phone', () async {
    downloads.initialStatuses = {1: DownloadStatus.downloaded};
    final c = cubit();
    addTearDown(c.close);
    await c.load();
    expect(c.state.onDevice, DownloadTier.educational);

    await c.remove();

    expect(c.state, SessionDownloadLevel.none);
  });
}
