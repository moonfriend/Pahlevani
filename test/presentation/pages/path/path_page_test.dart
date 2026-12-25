import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/path/path_node_popup.dart';
import 'package:pahlevani/presentation/pages/path/path_page.dart';
import 'package:pahlevani/presentation/widgets/path/path_map.dart';

import '../../../fakes/fake_audio_catalog_repository.dart';
import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_path_progress_repository.dart';
import '../../../fakes/fake_path_repository.dart';
import '../../../fakes/fake_skill.dart';
import '../../../fakes/fake_training_session_repository.dart';
import '../../../fakes/test_seed_data.dart';

PathDetail _buildPath({int extraNodes = 0}) => PathDetail(
      id: 1,
      name: 'Main Path',
      nodes: [
        const PathNode(
          id: 10,
          kind: PathNodeKind.godar,
          position: 0,
          title: 'Pre-entry',
          items: [QuotePathItem(id: 100, text: 'Quote')],
        ),
        const PathNode(
          id: 11,
          kind: PathNodeKind.milestone,
          position: 1,
          title: 'Khan of Fire',
          items: [QuotePathItem(id: 101, text: 'Quote 2')],
        ),
        for (var i = 0; i < extraNodes; i++)
          PathNode(
            id: 20 + i,
            kind: PathNodeKind.godar,
            position: 2 + i,
            title: 'Godar ${i + 1}',
            items: [QuotePathItem(id: 200 + i, text: 'q')],
          ),
      ],
    );

Widget _buildHarness({
  required PathDetail path,
  Map<int, int> counts = const {},
}) {
  final pathCubit = PathCubit(
    pathRepository: FakePathRepository(path),
    progressRepository: FakePathProgressRepository(counts: counts),
    performedSessions: FakePerformedSessionRepository(),
    sessions: FakeTrainingSessionRepository(buildTestSnapshot()),
  );
  final trainingSessionCubit = TrainingSessionCubit(
    sessionRepository: FakeTrainingSessionRepository(buildTestSnapshot()),
    downloadRepository: FakeDownloadRepository(),
    audioCatalogRepository: FakeAudioCatalogRepository(),
  );
  return MultiBlocProvider(
    providers: [
      BlocProvider<PathCubit>.value(value: pathCubit),
      BlocProvider<TrainingSessionCubit>.value(value: trainingSessionCubit),
    ],
    child: MaterialApp(
      theme: PahlevaniTheme.light(),
      home: const PathPage(),
    ),
  );
}

Future<void> _load(WidgetTester tester, Widget harness) async {
  await tester.pumpWidget(harness);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows a stop per node, in order, on one map', (tester) async {
    await _load(tester, _buildHarness(path: _buildPath()));

    expect(find.byType(PathMap), findsOneWidget);
    expect(find.byKey(const ValueKey('path-stop-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('path-stop-11')), findsOneWidget);
    expect(find.text('Pre-entry'), findsOneWidget);
    expect(find.text('Khan of Fire'), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const ValueKey('path-stop-10'))).dy,
      greaterThan(
          tester.getCenter(find.byKey(const ValueKey('path-stop-11'))).dy),
    );
  });

  testWidgets('a new user is marked on node 0', (tester) async {
    await _load(tester, _buildHarness(path: _buildPath()));

    final marker = find.byKey(const ValueKey('path-you-are-here'));
    expect(marker, findsOneWidget);
    expect(
      find.descendant(
          of: find.byKey(const ValueKey('path-stop-10')), matching: marker),
      findsOneWidget,
    );
  });

  testWidgets('the marker moves to the first unfinished stop', (tester) async {
    await _load(tester, _buildHarness(path: _buildPath(), counts: {100: 1}));

    expect(
      find.descendant(
          of: find.byKey(const ValueKey('path-stop-11')),
          matching: find.byKey(const ValueKey('path-you-are-here'))),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('path-stop-done-10')), findsOneWidget);
  });

  testWidgets('a long path scrolls to the current stop', (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final counts = {100: 1, 101: 1, for (var i = 0; i < 9; i++) 200 + i: 1};

    await _load(tester,
        _buildHarness(path: _buildPath(extraNodes: 12), counts: counts));
    await tester.pumpAndSettle();

    final current = find.byKey(const ValueKey('path-stop-29'));
    expect(current.hitTestable(), findsOneWidget);
  });

  testWidgets('shows an empty-state message when the path has no nodes',
      (tester) async {
    const empty = PathDetail(id: 1, name: 'Main Path', nodes: []);
    await _load(tester, _buildHarness(path: empty));

    expect(find.text('No stops yet.'), findsOneWidget);
  });

  testWidgets('every stop is open: tapping a later stop opens its checklist',
      (tester) async {
    await _load(tester, _buildHarness(path: _buildPath()));

    await tester.tap(find.byKey(const ValueKey('path-stop-11')));
    await tester.pumpAndSettle();

    expect(find.byType(PathNodePopup), findsOneWidget);
    expect(find.text('Quote 2'), findsOneWidget);
  });
}
