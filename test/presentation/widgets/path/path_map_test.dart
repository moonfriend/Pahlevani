import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/core/theme/pahlevani_theme.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_node_kind.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';
import 'package:pahlevani/presentation/widgets/path/khan_landmark.dart';
import 'package:pahlevani/presentation/widgets/path/path_map.dart';

/// Stop ids 0, 1, 2 …; every third one is a khan.
List<PathNode> _nodes(int count) => [
      for (var i = 0; i < count; i++)
        PathNode(
            id: i,
            kind: i % 3 == 2 ? PathNodeKind.milestone : PathNodeKind.godar,
            position: i,
            title: 'Stop $i',
            titleFa: i == 2 ? 'خزر' : null,
            items: const []),
    ];

void main() {
  Future<void> show(WidgetTester tester, int count,
      {int? current, ThemeData? theme}) async {
    tester.view
      ..physicalSize = const Size(400, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? PahlevaniTheme.light(),
      home: Scaffold(
        body: PathMap(
          nodes: _nodes(count),
          statuses: {
            for (var i = 0; i < (current ?? count); i++) i: PathNodeStatus.done
          },
          progressOf: (_) => 0,
          currentNodeId: current,
          onOpenNode: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder stop(int id) => find.byKey(ValueKey('path-stop-$id'));

  testWidgets('the first stop is at the bottom and the path climbs up',
      (tester) async {
    await show(tester, 4, current: 0);
    for (var i = 0; i + 1 < 4; i++) {
      expect(tester.getCenter(stop(i)).dy,
          greaterThan(tester.getCenter(stop(i + 1)).dy));
    }
  });

  testWidgets('a long path opens at its foot for a new person', (tester) async {
    await show(tester, 20, current: 0);
    expect(stop(0).hitTestable(), findsOneWidget);
    expect(stop(19).hitTestable(), findsNothing);
  });

  testWidgets('a finished path opens at the top', (tester) async {
    await show(tester, 20);
    expect(stop(19).hitTestable(), findsOneWidget);
  });

  testWidgets('every khan has its own landmark, in the order of the journey',
      (tester) async {
    await show(tester, 24, current: 0);
    final landmarks = tester
        .widgetList<KhanLandmark>(
            find.byType(KhanLandmark, skipOffstage: false))
        .map((l) => l.landmark);
    // Eight khans: after Damavand the journey starts over.
    expect(landmarks, [...Landmark.values, Landmark.values.first]);
  });

  testWidgets('shows the Farsi name of a stop that has one', (tester) async {
    await show(tester, 3, current: 0, theme: PahlevaniTheme.dark());
    expect(find.text('خزر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
