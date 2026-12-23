import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/presentation/bloc/auth/auth_cubit.dart';
import 'package:pahlevani/presentation/bloc/tracking/training_history_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_sessions_ui_model.dart';
import 'package:pahlevani/presentation/pages/home/home_page.dart';
import 'package:pahlevani/presentation/pages/home/session_card.dart';
import 'package:pahlevani/presentation/pages/library/library_page.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_training_history_repository.dart';

HomeSession _session(int id, {int? slot}) => (
      session: TrainingSession(
          id: id,
          title: 'Session $id',
          description: '',
          difficulty: 3,
          homePosition: slot),
      moves: 5,
      minutes: 12,
      equipment: const [],
    );

final _sessions = [
  _session(1, slot: 1),
  _session(2, slot: 2),
  _session(3, slot: 3),
];

final _mark = find.byIcon(sessionDownloadedIcon);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// A downloaded session shows a small "on this phone" mark on its card, so
/// the athlete sees what plays offline before choosing.
void main() {
  setUp(() async => getIt.reset());

  testWidgets('a downloaded session card shows the mark', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: PahlevaniTheme.light(),
      home: Scaffold(
        body: Column(children: [
          SizedBox(
              height: 72,
              child: SessionCard(
                  session: _session(1),
                  compact: true,
                  downloaded: true,
                  onOpen: () {})),
          SizedBox(
              height: 72,
              child: SessionCard(
                  session: _session(2), compact: true, onOpen: () {})),
        ]),
      ),
    ));

    expect(_mark, findsOneWidget);
  });

  test('the downloaded ids come from the session list', () {
    final state = TrainingSessionLoaded(
      uiModel: TrainingSessionsUiModel(
        trainingSessions: [for (final s in _sessions) s.session],
        downloadStatuses: const {
          1: DownloadStatus.downloaded,
          2: DownloadStatus.error,
        },
      ),
    );
    expect(downloadedSessionIdsFrom(state), {1});
    expect(downloadedSessionIdsFrom(TrainingSessionInitial()), isEmpty);
  });

  testWidgets('the Library marks only downloaded sessions', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: PahlevaniTheme.light(),
      home: LibraryPage(
          moves: const [], sessions: _sessions, downloadedIds: const {2}),
    ));

    expect(_mark, findsOneWidget);
  });

  testWidgets('Home marks its main card and its small cards', (tester) async {
    _phone(tester);
    final history = TrainingHistoryCubit(
        historyRepository: FakeTrainingHistoryRepository());
    final auth = AuthCubit(repository: FakeAuthRepository());
    addTearDown(history.close);
    addTearDown(auth.close);
    await tester.runAsync(() async {
      await history.load();
      await auth.initialize();
    });
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: history),
        BlocProvider.value(value: auth),
      ],
      child: MaterialApp(
        theme: PahlevaniTheme.light(),
        home: HomePage(
          sessions: _sessions,
          downloadedIds: const {1, 2, 3},
          onOpenSession: (_) {},
          onOpenCalendar: () {},
        ),
      ),
    ));
    await tester.pump();

    expect(_mark, findsNWidgets(3));
  });
}
