import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/session_details.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/tracking/movement_key.dart';
import 'package:pahlevani/domain/entities/tracking/tracked_movement_count.dart';
import 'package:pahlevani/domain/usecases/tracking/detect_tracked_movements.dart';

const _sheno = Movement(id: 10, name: 'Shena');
const _meel = Movement(id: 20, name: 'Meel', titleFa: 'میل');

ItemDetail _detail({
  required int position,
  required int reps,
  required Movement movement,
  bool isTracked = false,
}) =>
    ItemDetail(
      item: TrainingItem(
        id: position,
        sessionId: 1,
        movementId: movement.id,
        position: position,
        prescription: RepsPresc(reps),
        isTracked: isTracked,
      ),
      movement: movement,
    );

void main() {
  group('detectTrackedMovements', () {
    test('returns an empty list when no items are tracked', () {
      final items = [_detail(position: 1, reps: 3, movement: _sheno)];
      expect(detectTrackedMovements(items), isEmpty);
    });

    test('sums programmed reps per movement, across its items', () {
      final items = [
        _detail(position: 1, reps: 3, movement: _sheno, isTracked: true),
        _detail(position: 2, reps: 5, movement: _sheno, isTracked: true),
        _detail(position: 3, reps: 2, movement: _meel, isTracked: true),
        _detail(position: 4, reps: 1, movement: _sheno), // untracked
      ];

      final result = detectTrackedMovements(items);

      final sheno = result.firstWhere((e) => e.key == MovementKey.of(_sheno));
      final meel = result.firstWhere((e) => e.key == MovementKey.of(_meel));
      expect(sheno.count, 8);
      expect(meel.count, 2);
      expect(result.length, 2);
    });

    test('display name comes from the movement (titleFa preferred)', () {
      final items = [
        _detail(position: 1, reps: 4, movement: _meel, isTracked: true),
      ];
      final result = detectTrackedMovements(items);
      expect(result.single.displayName, 'میل');
    });
  });

  group('countLoggedMovements', () {
    test('turns logged reps into counts, by move index', () {
      final items = [
        _detail(position: 0, reps: 3, movement: _meel, isTracked: true),
        _detail(position: 1, reps: 5, movement: _sheno),
      ];
      expect(countLoggedMovements(items, {0: 7}), [
        TrackedMovementCount(
            key: MovementKey.of(_meel), displayName: 'میل', count: 7),
      ]);
    });

    test('pools moves of the same movement, in first-seen order', () {
      final items = [
        _detail(position: 0, reps: 3, movement: _sheno, isTracked: true),
        _detail(position: 1, reps: 3, movement: _meel, isTracked: true),
        _detail(position: 2, reps: 3, movement: _sheno, isTracked: true),
      ];
      final counts = countLoggedMovements(items, {0: 10, 1: 4, 2: 12});
      expect(counts.map((c) => (c.key, c.count)), [
        (MovementKey.of(_sheno), 22),
        (MovementKey.of(_meel), 4),
      ]);
    });

    test('skipped moves and out-of-range indexes are left out', () {
      final items = [
        _detail(position: 0, reps: 3, movement: _meel, isTracked: true),
      ];
      expect(countLoggedMovements(items, {}), isEmpty);
      expect(countLoggedMovements(items, {5: 3}), isEmpty);
    });
  });
}
