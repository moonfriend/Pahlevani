import 'package:pahlevani/data/mappers/movement_id.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LearntMovementsRepositoryImpl implements LearntMovementsRepository {
  static const _keyLearntIds = 'learnt_exercises.ids';

  @override
  Future<Set<int>> getLearntMovementIds() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_keyLearntIds) ?? const [];
    return stored.map(int.parse).map(movementOfOldExercise).toSet();
  }

  @override
  Future<void> setMovementLearnt(int movementId, bool learnt) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = await getLearntMovementIds();
    if (learnt) {
      ids.add(movementId);
    } else {
      ids.remove(movementId);
    }
    await prefs.setStringList(
        _keyLearntIds, ids.map((id) => id.toString()).toList());
  }
}
