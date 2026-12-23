import 'package:pahlevani/data/dtos/movement_info_row.dart';
import 'package:pahlevani/data/dtos/movement_row.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/dtos/training_session_row.dart';
import 'package:pahlevani/data/mappers/movement_groups.dart';
import 'package:pahlevani/data/mappers/row_to_domain.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/session_details.dart';
import 'package:collection/collection.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import '../../domain/entities/training_session/training_item.dart';

/// ======== ASSEMBLY HELPERS ========
/// These functions convert a "snapshot" of three tables into
/// - maps of domain objects (useful for repository storage), and
/// - a ready `SessionDetail` for a chosen session.

class DomainSnapshot {
  final Map<int, TrainingSession> sessionsById;
  final Map<int, List<TrainingItem>> itemsBySessionId; // ordered
  final Map<int, Movement> movementsById;

  /// Ladders and where this person stands on each; filled only by
  /// DynamicSessionRepository.
  final Map<int, Progression> laddersById;
  final Map<int, LadderStep> ladderSteps;

  DomainSnapshot({
    required this.sessionsById,
    required this.itemsBySessionId,
    required this.movementsById,
    this.laddersById = const {},
    this.ladderSteps = const {},
  });

  bool get isNotEmpty => sessionsById.isNotEmpty;
  bool get isEmpty => sessionsById.isEmpty;
}

class NullDomainSnapshot extends DomainSnapshot {
  NullDomainSnapshot()
      : super(
          sessionsById: {},
          itemsBySessionId: {},
          movementsById: {},
        );
}

/// Build normalized domain maps from raw DB rows.
DomainSnapshot buildDomainSnapshot({
  required List<TrainingSessionRow> sessionRows,
  required List<TrainingItemRow> itemRows,
  required List<MovementRow> movementRows,
  List<MovementInfoRow> movementInfoRows = const [],
  List<Map<String, dynamic>> equipmentRows = const [],
  List<Map<String, dynamic>> familyRows = const [],
}) {
  final sessionsById = {for (final s in sessionRows.map(mapSession)) s.id: s};

  final movementInfoById = {for (final m in movementInfoRows) m.movementId: m};

  final equipment = equipmentByMovement(equipmentRows);
  final families = familyPlaceByMovement(familyRows);

  final grouped = <int, List<TrainingItem>>{};
  for (final row in itemRows) {
    final item = mapItem(row);
    grouped.putIfAbsent(item.sessionId, () => []).add(item);
  }
  for (final list in grouped.values) {
    list.sortBy<num>((i) => i.position);
  }

  final movementsById = {
    for (final m in movementRows)
      m.id: mapMovement(
        m,
        info: movementInfoById[m.id],
        equipment: equipment[m.id] ?? const [],
        family: families[m.id],
      )
  };

  return DomainSnapshot(
    sessionsById: sessionsById,
    itemsBySessionId: grouped,
    movementsById: movementsById,
  );
}

/// Build a snapshot directly from already-mapped domain objects.
/// Used by the Hive offline-fallback path where exercises are already
/// denormalized (movement fields were embedded when the cache was written).
DomainSnapshot buildDomainSnapshotFromDomain({
  required List<TrainingSession> sessions,
  required List<TrainingItem> items,
  required List<Movement> movements,
}) {
  final sessionsById = {for (final s in sessions) s.id: s};
  final movementsById = {for (final e in movements) e.id: e};

  final grouped = <int, List<TrainingItem>>{};
  for (final item in items) {
    grouped.putIfAbsent(item.sessionId, () => []).add(item);
  }
  for (final list in grouped.values) {
    list.sortBy<num>((i) => i.position);
  }

  return DomainSnapshot(
    sessionsById: sessionsById,
    itemsBySessionId: grouped,
    movementsById: movementsById,
  );
}

/// Build a read model for one session (ready for the UI)
SessionDetail buildSessionDetail(int sessionId, DomainSnapshot snap) {
  final session = snap.sessionsById[sessionId];
  if (session == null) {
    throw StateError('Session $sessionId not found');
  }
  final items = snap.itemsBySessionId[sessionId] ?? const <TrainingItem>[];
  final details = <ItemDetail>[];
  for (final it in items) {
    final ex = snap.movementsById[it.movementId];
    if (ex == null) {
      // You can choose to skip or throw; here we fail fast.
      throw StateError('Movement ${it.movementId} not found for item ${it.id}');
    }
    details.add(ItemDetail(item: it, movement: ex));
  }
  return SessionDetail(session: session, items: details);
}
