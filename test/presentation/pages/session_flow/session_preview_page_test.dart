import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/audio_catalog/morshed.dart';
import 'package:pahlevani/domain/entities/audio_catalog/movement_audio_track.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/presentation/bloc/audio_catalog/audio_catalog_cubit.dart';
import 'package:pahlevani/presentation/bloc/player/player_mode.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/library/learning_card_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/session_preview_page.dart';
import 'package:pahlevani/presentation/widgets/kashi/kashi_labels.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_download_dialog_deps.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';
import '../../../fakes/fake_training_session_repository.dart';

final _session = TrainingSession(
    id: 1, title: 'Full Pahlevani', description: '', difficulty: 1);

const _shena = Movement(
  id: 101,
  name: 'Shena',
  movementTypeId: 7,
  cues: ['Back long'],
);
const _charkh = Movement(id: 102, name: 'Charkh', movementTypeId: 8);

DomainSnapshot _snapshot({List<String> equipment = const []}) => DomainSnapshot(
      sessionsById: {1: _session},
      itemsBySessionId: {
        1: const [
          TrainingItem(
              id: 1,
              sessionId: 1,
              movementId: 101,
              position: 0,
              prescription: RepsPresc(40),
              isTracked: true),
          TrainingItem(
              id: 2,
              sessionId: 1,
              movementId: 102,
              position: 1,
              prescription: RepsPresc(3)),
        ],
      },
      movementsById: {
        101: _shena,
        102: equipment.isEmpty
            ? _charkh
            : Movement(
                id: 102,
                name: 'Charkh',
                movementTypeId: 8,
                equipment: equipment),
      },
    );

final _catalogRepo = FakeAudioCatalogRepository(
  morsheds: const [
    Morshed(id: 1, name: 'Ali', isDefault: true),
    Morshed(id: 2, name: 'Sirvan'),
  ],
  tracks: const [
    // Shena: 20 reps in 300s → 40 reps = 600s = 10 min.
    MovementAudioTrack(
        id: 1,
        movementTypeId: 7,
        morshedId: 1,
        audioUrl: 'https://a.mp3',
        repetitionsDefault: 20,
        durationSeconds: 300),
  ],
);

Future<List<PlayerMode>> _pump(WidgetTester tester,
    {Size size = const Size(360, 740),
    List<String> equipment = const []}) async {
  final started = <PlayerMode>[];
  await getIt.reset();
  registerDownloadDialogFakes(_catalogRepo);
  getIt.registerSingleton<LearntMovementsRepository>(
      FakeLearntMovementsRepository());
  addTearDown(getIt.reset);

  _catalogRepo.selectedMorshedId = null;
  final sessions = TrainingSessionCubit(
    sessionRepository:
        FakeTrainingSessionRepository(_snapshot(equipment: equipment)),
    downloadRepository: FakeDownloadRepository(),
    audioCatalogRepository: _catalogRepo,
  );
  await sessions.initialize();
  final catalog = AudioCatalogCubit(repository: _catalogRepo);
  await catalog.load();
  addTearDown(sessions.close);
  addTearDown(catalog.close);

  // tester.view, so MediaQuery (and the layout) see this size.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: sessions),
      BlocProvider.value(value: catalog),
    ],
    child: MaterialApp(
      theme: PahlevaniTheme.dark(),
      home: SessionPreviewPage(
        session: _session,
        onStart: (_, mode) => started.add(mode),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return started;
}

void main() {
  testWidgets('shows the session, its moves in order and the REPS marks',
      (tester) async {
    await _pump(tester);

    expect(find.text('Full Pahlevani'), findsOneWidget);
    expect(find.textContaining('2 moves'), findsOneWidget);
    final shena = tester.getTopLeft(find.text('Shena'));
    final charkh = tester.getTopLeft(find.text('Charkh'));
    expect(shena.dy, lessThan(charkh.dy));
    expect(find.byType(KashiRepsTag), findsNothing,
        reason: 'reps are plain text now');
    expect(find.text('40 reps · 10 min'), findsOneWidget,
        reason: 'Shena is counted: its reps and time with the Morshed');
  });

  testWidgets('the morshed dropdown shows and changes the app-wide choice',
      (tester) async {
    await _pump(tester);
    expect(find.text('Ali'), findsOneWidget, reason: 'the default morshed');

    await tester.tap(find.text('Ali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sirvan').last);
    await tester.pumpAndSettle();

    expect(_catalogRepo.selectedMorshedId, 2);
    // Their recordings first, then the video-sync heads-up.
    expect(find.text("Download Sirvan's recordings"), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Video sync heads-up'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Sirvan'), findsOneWidget);
  });

  testWidgets(
      '"Start the Training" starts Learning mode, so cards show for moves '
      'not yet learnt', (tester) async {
    final started = await _pump(tester);
    expect(find.text('Educational'), findsNothing);

    await tester.tap(find.text('Start the Training'));
    await tester.pump();
    expect(started, [PlayerMode.learning]);
  });

  testWidgets('a small link below starts athlete mode', (tester) async {
    final started = await _pump(tester);
    final link = find.text('Start in athlete mode (no learning breaks)');
    expect(tester.getRect(link).top,
        greaterThan(tester.getRect(find.text('Start the Training')).bottom));
    await tester.tap(link);
    await tester.pump();
    expect(started, [PlayerMode.athlete]);
  });

  testWidgets('asks to review the moves first, above the list', (tester) async {
    await _pump(tester);
    final review = find.text('Review your moves before starting the session.');
    expect(review, findsOneWidget);
    expect(tester.getRect(review).top,
        lessThan(tester.getRect(find.text('Shena')).top));
  });

  testWidgets('a move\'s card says to learn the move first', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Shena'));
    await tester.pumpAndSettle();
    expect(find.text(learnFirstHint), findsOneWidget);
  });

  testWidgets('a warm-up reminder sits above Start', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Warm up first'), findsOneWidget);
  });

  testWidgets('tapping a move opens the Library\'s learning card',
      (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Shena'));
    await tester.pumpAndSettle();

    expect(find.byType(LearningCardPage), findsOneWidget);
    expect(find.text('40 reps'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Back long'), 80,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Back long'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Back long'), findsNothing);
  });

  for (final size in const [Size(834, 1194), Size(1440, 900)]) {
    testWidgets(
        '$size: the session panel with the start buttons on the left, the '
        'moves on the right', (tester) async {
      final started = await _pump(tester, size: size);
      expect(tester.takeException(), isNull);

      final title = tester.getRect(find.text('Full Pahlevani'));
      final start = tester.getRect(find.text('Start the Training'));
      final shena = tester.getRect(find.text('Shena'));
      expect(shena.left, greaterThan(title.right));
      expect(shena.left, greaterThan(start.right));
      expect(shena.top, lessThan(size.height / 3),
          reason: 'the list starts at the top, beside the header');
      expect(find.text('MOVES · TAP ONE TO WATCH HOW'), findsOneWidget);

      await tester.tap(find.text('Start the Training'));
      expect(started, [PlayerMode.learning]);
    });
  }

  for (final size in const [
    Size(600, 700),
    Size(1100, 640),
    Size(2560, 1440)
  ]) {
    testWidgets('no overflow at $size', (tester) async {
      await _pump(tester, size: size);
      expect(tester.takeException(), isNull);
    });
  }

  group('equipment', () {
    testWidgets('a session whose moves need meel links to the meel guide',
        (tester) async {
      await _pump(tester, equipment: ['Meel']);
      expect(find.text('This session needs meel.'), findsOneWidget);
      expect(find.text('How to get your meel'), findsOneWidget);
    });

    testWidgets('on tablet and web too', (tester) async {
      await _pump(tester, equipment: ['Meel'], size: const Size(1280, 800));
      expect(find.text('How to get your meel'), findsOneWidget);
    });

    testWidgets('names everything, and has no meel guide without meel',
        (tester) async {
      await _pump(tester, equipment: ['Sang', 'Kabbade', 'Box']);
      expect(find.text('This session needs box, kabbade and sang.'),
          findsOneWidget);
      expect(find.text('How to get your meel'), findsNothing);
    });

    testWidgets('a session without equipment says nothing about it',
        (tester) async {
      await _pump(tester);
      expect(find.textContaining('This session needs'), findsNothing);
      expect(find.text('How to get your meel'), findsNothing);
    });
  });
}
