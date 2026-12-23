import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/models/hive_models.dart';
import 'package:pahlevani/data/repositories_impl/learnt_movements_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What was stored before sessions pointed at movements must still mean the
/// same move. Exercise 60 was a second recording of movement 59.
void main() {
  test('a server without the movement column still gives the right move', () {
    TrainingItemRow row(Map<String, Object?> ids) => TrainingItemRow.fromJson(
        {'training_session_id': 1, 'position': 0, ...ids});
    expect(row({'exercise_id': 7}).movementId, 7);
    expect(row({'exercise_id': 60}).movementId, 59);
  });

  test('the movement column decides when both are there', () {
    final row = TrainingItemRow.fromJson({
      'training_session_id': 1,
      'position': 0,
      'exercise_id': 7,
      'movement_id': 80,
    });
    expect(row.movementId, 80);
  });

  test('an item cached by an older app opens the right move offline', () {
    final cached = HiveTrainingSessionItem(
        trainingSessionId: 1, itemId: 60, position: 0, repsToDo: 5);
    expect(cached.toDomain().movementId, 59);
  });

  group('moves marked learnt by an older app', () {
    setUp(() => SharedPreferences.setMockInitialValues({
          'learnt_exercises.ids': ['7', '60'],
        }));

    test('stay learnt', () async {
      expect(await LearntMovementsRepositoryImpl().getLearntMovementIds(),
          {7, 59});
    });

    test('can be unmarked', () async {
      final repository = LearntMovementsRepositoryImpl();
      await repository.setMovementLearnt(59, false);
      expect(await repository.getLearntMovementIds(), {7});
    });
  });
}
