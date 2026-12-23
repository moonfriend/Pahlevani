import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/dtos/movement_row.dart';
import 'package:pahlevani/data/dtos/movement_info_row.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/dtos/training_session_row.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';

// ---------- helpers ----------

TrainingSessionRow sessionRow(int id, {String? title}) =>
    TrainingSessionRow(id: id, title: title ?? 'Session $id');

MovementRow movementRow(int id) =>
    MovementRow(id: id, name: 'Move $id', mediaType: 'none');

TrainingItemRow itemRow({
  required int sessionId,
  required int movementId,
  required int position,
  int repsToDo = 1,
}) =>
    TrainingItemRow(
      trainingSessionId: sessionId,
      movementId: movementId,
      position: position,
      repsToDo: repsToDo,
    );

TrainingSession domainSession(int id) => TrainingSession(
      id: id,
      title: 'Session $id',
      description: '',
      difficulty: 1,
    );

Movement domainMovement(int id) => Movement(id: id, name: 'Move $id');

TrainingItem domainItem({
  required int sessionId,
  required int movementId,
  required int position,
}) =>
    TrainingItem(
      id: 100 * sessionId + position,
      sessionId: sessionId,
      movementId: movementId,
      position: position,
      prescription: const RepsPresc(1),
    );

// ---------- tests ----------

void main() {
  // ---------- NullDomainSnapshot ----------

  group('NullDomainSnapshot', () {
    test('isEmpty is true', () {
      expect(NullDomainSnapshot().isEmpty, isTrue);
    });

    test('isNotEmpty is false', () {
      expect(NullDomainSnapshot().isNotEmpty, isFalse);
    });

    test('all maps are empty', () {
      final snap = NullDomainSnapshot();
      expect(snap.sessionsById, isEmpty);
      expect(snap.itemsBySessionId, isEmpty);
      expect(snap.movementsById, isEmpty);
    });
  });

  // ---------- buildDomainSnapshot ----------

  group('buildDomainSnapshot', () {
    test('empty inputs produce empty snapshot', () {
      final snap = buildDomainSnapshot(
        sessionRows: [],
        itemRows: [],
        movementRows: [],
      );
      expect(snap.isEmpty, isTrue);
    });

    test('movements carry their equipment and place in the family', () {
      final movements = buildDomainSnapshot(
        sessionRows: [],
        itemRows: [],
        movementRows: [movementRow(1), movementRow(2), movementRow(3)],
        equipmentRows: [
          {
            'name': 'Meel',
            'movement_equipment': [
              {'movement_id': 1}
            ]
          },
          {
            'name': 'Sang',
            'movement_equipment': [
              {'movement_id': 1}
            ]
          },
          {'name': 'Kabbade', 'movement_equipment': []},
        ],
        familyRows: [
          {
            'id': 7,
            'main_movement_id': 2,
            'movement_family_member': [
              {'movement_id': 2, 'position': 2},
              {'movement_id': 1, 'position': 1},
            ]
          },
        ],
      ).movementsById;
      expect(movements[1]!.equipment, ['Meel', 'Sang']);
      expect(movements[2]!.equipment, isEmpty);
      expect(movements[1]!.family,
          const FamilyPlace(id: 7, position: 1, isMain: false));
      expect(movements[2]!.family,
          const FamilyPlace(id: 7, position: 2, isMain: true));
      expect(movements[3]!.family, isNull);
    });

    test('sessions are keyed by id', () {
      final snap = buildDomainSnapshot(
        sessionRows: [sessionRow(1), sessionRow(2)],
        itemRows: [],
        movementRows: [],
      );
      expect(snap.sessionsById.keys, containsAll([1, 2]));
    });

    test('movements are keyed by id', () {
      final snap = buildDomainSnapshot(
        sessionRows: [],
        itemRows: [],
        movementRows: [movementRow(10), movementRow(11)],
      );
      expect(snap.movementsById.keys, containsAll([10, 11]));
    });

    test('each movement gets its own learning content', () {
      final snap = buildDomainSnapshot(
        sessionRows: [],
        itemRows: [],
        movementRows: [movementRow(10), movementRow(11)],
        movementInfoRows: [
          MovementInfoRow(movementId: 11, steps: ['Lower'])
        ],
      );
      expect(snap.movementsById[10]!.steps, isEmpty);
      expect(snap.movementsById[11]!.steps, ['Lower']);
    });

    test('items are grouped by sessionId', () {
      final snap = buildDomainSnapshot(
        sessionRows: [sessionRow(1), sessionRow(2)],
        itemRows: [
          itemRow(sessionId: 1, movementId: 10, position: 0),
          itemRow(sessionId: 1, movementId: 11, position: 1),
          itemRow(sessionId: 2, movementId: 10, position: 0),
        ],
        movementRows: [movementRow(10), movementRow(11)],
      );
      expect(snap.itemsBySessionId[1]!.length, 2);
      expect(snap.itemsBySessionId[2]!.length, 1);
    });

    test('items within a session are sorted ascending by position', () {
      final snap = buildDomainSnapshot(
        sessionRows: [sessionRow(1)],
        itemRows: [
          itemRow(sessionId: 1, movementId: 10, position: 2),
          itemRow(sessionId: 1, movementId: 11, position: 0),
          itemRow(sessionId: 1, movementId: 12, position: 1),
        ],
        movementRows: [movementRow(10), movementRow(11), movementRow(12)],
      );
      final positions =
          snap.itemsBySessionId[1]!.map((i) => i.position).toList();
      expect(positions, [0, 1, 2]);
    });

    test('session with no items has empty list in itemsBySessionId', () {
      final snap = buildDomainSnapshot(
        sessionRows: [sessionRow(1)],
        itemRows: [],
        movementRows: [],
      );
      expect(snap.itemsBySessionId[1], isNull);
    });

    test('isNotEmpty is true when sessions present', () {
      final snap = buildDomainSnapshot(
        sessionRows: [sessionRow(1)],
        itemRows: [],
        movementRows: [],
      );
      expect(snap.isNotEmpty, isTrue);
    });
  });

  // ---------- buildDomainSnapshotFromDomain ----------

  group('buildDomainSnapshotFromDomain', () {
    test('empty inputs produce empty snapshot', () {
      final snap = buildDomainSnapshotFromDomain(
        sessions: [],
        items: [],
        movements: [],
      );
      expect(snap.isEmpty, isTrue);
    });

    test('sessions keyed by id', () {
      final snap = buildDomainSnapshotFromDomain(
        sessions: [domainSession(1), domainSession(2)],
        items: [],
        movements: [],
      );
      expect(snap.sessionsById.keys, containsAll([1, 2]));
    });

    test('movements keyed by id', () {
      final snap = buildDomainSnapshotFromDomain(
        sessions: [],
        items: [],
        movements: [domainMovement(5), domainMovement(6)],
      );
      expect(snap.movementsById.keys, containsAll([5, 6]));
    });

    test('items grouped by sessionId and sorted by position', () {
      final snap = buildDomainSnapshotFromDomain(
        sessions: [domainSession(1)],
        items: [
          domainItem(sessionId: 1, movementId: 10, position: 1),
          domainItem(sessionId: 1, movementId: 11, position: 0),
        ],
        movements: [domainMovement(10), domainMovement(11)],
      );
      final positions =
          snap.itemsBySessionId[1]!.map((i) => i.position).toList();
      expect(positions, [0, 1]);
    });
  });

  // ---------- buildSessionDetail ----------

  group('buildSessionDetail', () {
    DomainSnapshot snapshotWith({
      required List<TrainingSession> sessions,
      required List<TrainingItem> items,
      required List<Movement> movements,
    }) =>
        buildDomainSnapshotFromDomain(
          sessions: sessions,
          items: items,
          movements: movements,
        );

    test('returns SessionDetail with session and ordered items', () {
      final snap = snapshotWith(
        sessions: [domainSession(1)],
        items: [
          domainItem(sessionId: 1, movementId: 10, position: 1),
          domainItem(sessionId: 1, movementId: 11, position: 0),
        ],
        movements: [domainMovement(10), domainMovement(11)],
      );
      final detail = buildSessionDetail(1, snap);
      expect(detail.session.id, 1);
      expect(detail.items.length, 2);
      expect(detail.items[0].item.position, 0);
      expect(detail.items[1].item.position, 1);
    });

    test('returns SessionDetail with empty items for session that has none',
        () {
      final snap = snapshotWith(
        sessions: [domainSession(1)],
        items: [],
        movements: [],
      );
      final detail = buildSessionDetail(1, snap);
      expect(detail.items, isEmpty);
    });

    test('throws StateError when session not found', () {
      final snap = NullDomainSnapshot();
      expect(() => buildSessionDetail(99, snap), throwsStateError);
    });

    test('throws StateError when movement missing for an item', () {
      final snap = snapshotWith(
        sessions: [domainSession(1)],
        items: [domainItem(sessionId: 1, movementId: 999, position: 0)],
        movements: [], // movement 999 is missing
      );
      expect(() => buildSessionDetail(1, snap), throwsStateError);
    });

    test('joins ItemDetail with correct movement for each item', () {
      final snap = snapshotWith(
        sessions: [domainSession(1)],
        items: [domainItem(sessionId: 1, movementId: 10, position: 0)],
        movements: [domainMovement(10)],
      );
      final detail = buildSessionDetail(1, snap);
      expect(detail.items[0].movement.id, 10);
    });
  });
}
