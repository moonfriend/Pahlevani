import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/presentation/pages/home/home_page.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/presentation/pages/library/learning_card_page.dart';
import 'package:pahlevani/presentation/pages/library/library_page.dart';
import 'package:pahlevani/presentation/widgets/player/learnt_toggle.dart';

import '../../../fakes/fake_download_repository.dart';
import '../../../fakes/fake_learnt_movements_repository.dart';

const _moves = [
  Movement(
      id: 1, name: 'Vorod', titleFa: 'ورود', description: 'Entering the gowd.'),
  Movement(
      id: 2,
      name: 'Shena Sar Navazi',
      titleFa: 'شنا',
      description: 'A wave-like press on the board.'),
  Movement(id: 3, name: 'Meel Giri'),
  Movement(id: 4, name: 'Charkh'),
  Movement(id: 5, name: 'Sang'),
  Movement(id: 6, name: 'Pa Zadan'),
];

HomeSession _session(int id, String title, {int? slot}) => (
      session: TrainingSession(
          id: id,
          title: title,
          description: '',
          difficulty: 3,
          homePosition: slot),
      moves: 5,
      minutes: 12,
      equipment: const [],
    );

final _sessions = [
  _session(3, 'Advanced Sang and Kabbade'),
  _session(4, 'Sheno Explosion', slot: 2),
  _session(2, 'Full Pahlevani', slot: 1),
];

final _opened = <TrainingSession>[];
final _menus = <TrainingSession>[];

Future<void> _pump(WidgetTester tester,
    {Size size = const Size(360, 740),
    ThemeData? theme,
    List<Movement> moves = _moves,
    Map<int, List<Movement>> versions = const {}}) async {
  _opened.clear();
  _menus.clear();
  // tester.view, so MediaQuery (and the layout) see this size.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? PahlevaniTheme.light(),
    home: LibraryPage(
      moves: moves,
      versions: versions,
      sessions: _sessions,
      onOpenSession: _opened.add,
      onSessionMenu: _menus.add,
    ),
  ));
}

void main() {
  setUp(() async {
    await getIt.reset();
    getIt
      ..registerSingleton<LearntMovementsRepository>(
          FakeLearntMovementsRepository())
      ..registerSingleton<DownloadRepository>(FakeDownloadRepository());
  });
  tearDown(getIt.reset);

  testWidgets(
      'every session is listed, Home\'s first in their order, then the '
      'rest by title', (tester) async {
    await _pump(tester, size: const Size(360, 2000));
    expect(find.text('SESSIONS'), findsOneWidget);
    final tops = [
      for (final t in [
        'Full Pahlevani',
        'Sheno Explosion',
        'Advanced Sang and Kabbade'
      ])
        tester.getRect(find.text(t)).top
    ];
    expect(tops[0], lessThan(tops[1]));
    expect(tops[1], lessThan(tops[2]));
  });

  testWidgets('moves first, sessions at the bottom', (tester) async {
    await _pump(tester, size: const Size(360, 2000));
    expect(tester.getRect(find.text('MOVES')).top,
        lessThan(tester.getRect(find.text('SESSIONS')).top));
    expect(tester.getRect(find.text('Charkh')).top,
        lessThan(tester.getRect(find.text('Full Pahlevani')).top));
  });

  testWidgets('a move without a learning video says so on its thumbnail',
      (tester) async {
    await _pump(tester, size: const Size(360, 2000), moves: const [
      Movement(id: 1, name: 'Vorod', videoUrl: 'https://x/v.mp4'),
      Movement(id: 2, name: 'Charkh', description: 'Spin.'),
    ]);
    expect(find.text('VIDEO COMING SOON'), findsOneWidget);
    final label = tester.getRect(find.text('VIDEO COMING SOON'));
    final charkh = tester.getRect(find.text('Charkh'));
    expect(label.bottom, lessThan(charkh.top),
        reason: 'on Charkh\'s thumbnail');
    expect(label.left, greaterThanOrEqualTo(charkh.left - 10));
  });

  testWidgets('sessions without meel say NO EQUIPMENT', (tester) async {
    await _pump(tester, size: const Size(360, 2000));
    expect(find.text('NO EQUIPMENT'), findsNWidgets(_sessions.length));
  });

  testWidgets('tapping a session opens it; long-press its hidden menu',
      (tester) async {
    await _pump(tester, size: const Size(360, 2000));
    await tester.tap(find.text('Advanced Sang and Kabbade'));
    await tester.longPress(find.text('Sheno Explosion'));
    expect(_opened.map((s) => s.id), [3]);
    expect(_menus.map((s) => s.id), [4]);
  });

  testWidgets('title and move count', (tester) async {
    await _pump(tester);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('${_moves.length} moves'), findsOneWidget);
  });

  testWidgets('lists every real move with its Farsi name', (tester) async {
    await _pump(tester, size: const Size(360, 2000));
    for (final move in _moves) {
      expect(find.text(move.name), findsOneWidget, reason: move.name);
    }
    expect(find.text('ورود'), findsOneWidget);
  });

  testWidgets('tapping a move opens its learning card, with the Learnt switch',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Shena Sar Navazi'));
    await tester.pumpAndSettle();

    expect(find.byType(LearningCardPage), findsOneWidget);
    expect(find.text('A wave-like press on the board.'), findsOneWidget);
    expect(find.byType(LearntToggle), findsOneWidget);
    expect(find.text(learnFirstHint), findsNothing,
        reason: 'the hint is for cards opened from a session');
  });

  testWidgets('no moves yet: says so instead of an empty grid', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: PahlevaniTheme.light(),
      home: const LibraryPage(moves: []),
    ));
    expect(find.textContaining('No moves yet'), findsOneWidget);
  });

  for (final (size, columns) in const [
    (Size(390, 844), 2),
    (Size(834, 1194), 3),
    (Size(1440, 900), 4),
  ]) {
    testWidgets('$columns moves to a row at $size (the design\'s grid)',
        (tester) async {
      await _pump(tester, size: size);
      final firstRowTop = tester.getRect(find.text(_moves[0].name)).top;
      final inFirstRow = _moves
          .where((m) => tester.getRect(find.text(m.name)).top == firstRowTop)
          .length;
      expect(inFirstRow, columns);
    });
  }

  testWidgets('wider tiles get taller thumbnails', (tester) async {
    await _pump(tester, size: const Size(1440, 900));
    final name = tester.getRect(find.text(_moves[0].name));
    final tileTop = tester
        .getRect(find
            .ancestor(
                of: find.text(_moves[0].name), matching: find.byType(InkWell))
            .first)
        .top;
    expect(name.top - tileTop, greaterThan(180));
  });

  for (final size in const [
    Size(360, 740),
    Size(320, 568),
    Size(600, 800),
    Size(1100, 700),
    Size(1440, 900),
    Size(2560, 1440),
  ]) {
    testWidgets('lays out without overflow at $size', (tester) async {
      await _pump(tester, size: size, theme: PahlevaniTheme.dark());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'a family is one card that steps through its versions, each with its '
      'own text and Learnt switch', (tester) async {
    final learnt = FakeLearntMovementsRepository(learntIds: {1});
    getIt.unregister<LearntMovementsRepository>();
    getIt.registerSingleton<LearntMovementsRepository>(learnt);
    const wall =
        Movement(id: 1, name: 'Wall push-up', description: 'At the wall.');
    const push = Movement(id: 2, name: 'Push-up', description: 'On the floor.');
    await _pump(tester, moves: [
      push
    ], versions: {
      2: [wall, push]
    });
    expect(find.text('2 VERSIONS'), findsOneWidget);

    await tester.tap(find.text('Push-up'));
    await tester.pumpAndSettle();
    expect(find.text('On the floor.'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.ensureVisible(find.text('Lighter'));
    await tester.tap(find.text('Lighter'));
    await tester.pumpAndSettle();
    expect(find.text('At the wall.'), findsOneWidget);
    expect(find.text('On the floor.'), findsNothing);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
  });
}
