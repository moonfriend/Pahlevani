/// Tracks which exercises the athlete has marked "Learnt" — Learning Mode
/// skips its pre-track prompt for these, starting them immediately instead.
/// Local-only for now (not synced to Supabase); keyed by `Movement.id`,
/// which is stable across sessions and across resolved-Morshed-audio swaps.
abstract class LearntMovementsRepository {
  Future<Set<int>> getLearntMovementIds();

  Future<void> setMovementLearnt(int movementId, bool learnt);
}
