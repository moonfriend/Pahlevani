import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';

/// In-memory fake for [LearntMovementsRepository] — no real SharedPreferences
/// involved, so tests don't need `SharedPreferences.setMockInitialValues`.
class FakeLearntMovementsRepository implements LearntMovementsRepository {
  FakeLearntMovementsRepository({Set<int>? learntIds})
      : learntIds = learntIds ?? {};

  Set<int> learntIds;

  @override
  Future<Set<int>> getLearntMovementIds() async => Set.of(learntIds);

  @override
  Future<void> setMovementLearnt(int movementId, bool learnt) async {
    if (learnt) {
      learntIds.add(movementId);
    } else {
      learntIds.remove(movementId);
    }
  }
}
