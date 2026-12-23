import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/audio_catalog/morshed.dart';
import 'package:pahlevani/domain/entities/audio_catalog/movement_audio_track.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/presentation/bloc/audio_catalog/audio_catalog_cubit.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_level_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/session_flow/session_preview_page.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_download_dialog_deps.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';

final _session = TrainingSession(
    id: 1, title: 'Full Pahlevani', description: '', difficulty: 1);
const _audio = 'https://cdn/shena.mp3';
const _video = 'https://cdn/shena.mp4';
const _poster = 'https://cdn/shena.jpg';

DomainSnapshot _snapshot() => DomainSnapshot(
      sessionsById: {1: _session},
      itemsBySessionId: {
        1: const [
          TrainingItem(
              id: 1,
              sessionId: 1,
              movementId: 101,
              position: 0,
              prescription: RepsPresc(40)),
        ],
      },
      movementsById: {
        101: const Movement(
          id: 101,
          name: 'Shena',
          movementTypeId: 7,
          media: MovementMedia(type: 'video', src: _video, poster: _poster),
        ),
      },
    );

final _catalogRepo = FakeAudioCatalogRepository(
  morsheds: const [Morshed(id: 1, name: 'Ali', isDefault: true)],
  tracks: const [
    MovementAudioTrack(
        id: 1,
        movementTypeId: 7,
        morshedId: 1,
        audioUrl: _audio,
        repetitionsDefault: 20),
  ],
);

/// Choosing a session asks about the download at once (not only at Start),
/// and a session downloaded as audio only keeps offering its videos.
void main() {
  late FakeDownloadRepository downloads;
  late TrainingSessionCubit sessions;

  Future<void> pumpApp(WidgetTester tester, {required bool downloaded}) async {
    await getIt.reset();
    registerDownloadDialogFakes(_catalogRepo);
    getIt.registerSingleton<LearntMovementsRepository>(
        FakeLearntMovementsRepository());
    addTearDown(getIt.reset);
    downloads = FakeDownloadRepository(initialStatuses: {
      if (downloaded) 1: DownloadStatus.downloaded,
    });
    // The download window resolves these from getIt: same data as the page.
    getIt
      ..unregister<DownloadRepository>()
      ..registerSingleton<DownloadRepository>(downloads)
      ..unregister<TrainingSessionRepository>()
      ..registerSingleton<TrainingSessionRepository>(
          FakeTrainingSessionRepository(_snapshot()));
    sessions = TrainingSessionCubit(
      sessionRepository: FakeTrainingSessionRepository(_snapshot()),
      downloadRepository: downloads,
      audioCatalogRepository: _catalogRepo,
    );
    await sessions.initialize();
    final catalog = AudioCatalogCubit(repository: _catalogRepo);
    await catalog.load();
    getIt.registerSingleton<AudioCatalogCubit>(catalog); // the preview route
    addTearDown(sessions.close);
    addTearDown(catalog.close);
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: sessions),
        BlocProvider.value(value: catalog),
      ],
      child: MaterialApp(
        theme: PahlevaniTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openSessionPreview(context, _session),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
  }

  SessionDownloadLevelCubit levelCubit() => SessionDownloadLevelCubit(
        sessionId: 1,
        sessionRepository: FakeTrainingSessionRepository(_snapshot()),
        audioCatalogRepository: _catalogRepo,
        downloadRepository: downloads,
        remover: downloads,
      );

  Future<void> pumpPreview(WidgetTester tester, Set<String> local) async {
    await pumpApp(tester, downloaded: true);
    downloads.localUrls = local;
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: sessions),
        BlocProvider.value(value: AudioCatalogCubit(repository: _catalogRepo)),
      ],
      child: MaterialApp(
        theme: PahlevaniTheme.dark(),
        home: SessionPreviewPage(
            session: _session, downloadLevel: levelCubit, onStart: (_, __) {}),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('choosing a session not yet downloaded asks before the preview',
      (tester) async {
    await pumpApp(tester, downloaded: false);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget,
        reason: 'the download question comes when the session is chosen');
    expect(find.byType(SessionPreviewPage), findsNothing);
  });

  testWidgets('a downloaded session opens its preview straight away',
      (tester) async {
    await pumpApp(tester, downloaded: true);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SessionPreviewPage), findsOneWidget);
  });

  testWidgets('audio only on the phone → the preview offers to download more',
      (tester) async {
    await pumpPreview(tester, {_audio, _poster});

    expect(find.text('Audio only on this phone'), findsOneWidget);
    expect(find.text('Download more'), findsOneWidget);
  });

  testWidgets('everything on the phone → no download line', (tester) async {
    await pumpPreview(tester, {_audio, _poster, _video});

    expect(find.text('Download more'), findsNothing);
  });

  testWidgets('Download more opens the download window', (tester) async {
    await pumpPreview(tester, {_audio, _poster});
    await tester.tap(find.text('Download more'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(tierLabelFor(DownloadTier.followAlong)), findsOneWidget);
    expect(find.text(tierLabelFor(DownloadTier.audio)), findsNothing,
        reason: 'audio is already on the phone: only bigger tiers');
  });

  testWidgets('a downloaded session offers to remove it', (tester) async {
    await pumpPreview(tester, {_audio, _poster, _video});
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('Remove asks first, then frees the phone', (tester) async {
    await pumpPreview(tester, {_audio, _poster});
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove downloads?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(downloads.unmarked, [1]);
    expect(downloads.removedUrls, containsAll([_audio, _poster]));
    expect(find.text('Audio only on this phone'), findsNothing);
    expect(sessions.downloadStatusOf(1), DownloadStatus.notDownloaded,
        reason: 'the cards and Start see it at once');
  });

  testWidgets('Cancel keeps the download', (tester) async {
    await pumpPreview(tester, {_audio, _poster});
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(downloads.unmarked, isEmpty);
    expect(find.text('Audio only on this phone'), findsOneWidget);
  });
}

/// The dialog's label for [tier] (kept next to the test for readability).
String tierLabelFor(DownloadTier tier) => switch (tier) {
      DownloadTier.audio => 'Audio only',
      DownloadTier.followAlong => 'Audio + follow-along videos',
      DownloadTier.educational => 'Audio + follow-along + educational videos',
    };
