/// Features built but switched off for release 1 (the curated first
/// product, 2026-10-14). Each switch is the one place its feature is hidden;
/// flip it back to `true` to bring the feature back. See
/// `docs/hidden_features.md` for what else each feature needs.
abstract final class ReleaseFeatures {
  /// The Progress tab (shamseh, calendar, counted moves).
  static const progressTab = false;

  /// The old text variations on the learning card. Easier and harder
  /// versions are movements of their own now; the card shows the session's
  /// reps instead.
  static const moveVariations = false;

  /// The Rep log after each counted move. Release 1 logs no reps; the first
  /// update brings Shena/Meel totals on the Complete screen instead.
  static const repLogging = false;

  /// The shamseh on the Complete screen (one tile per session). Release 1
  /// marks the day in the calendar instead.
  static const shamseh = false;

  /// "Assign to a trainee" in a session's ⋮ menu (trainers). It cannot save:
  /// it sends a clock-based id that `training_session.id` (int) can't hold.
  /// Let the database hand out the id before switching this on.
  static const trainerAssignment = false;

  /// Progression ladders and Learn items (migrations 0055-0057). On: only
  /// people who see a session with a ladder meet it (admin sets who sees a
  /// session, the database enforces it). Off, the
  /// sessions that use them are hidden.
  static const progression = true;

  /// The Path (7khan) tab: the stops from the admin's Path tab, progress
  /// saved on the server, finished sessions counted on it. ON for testing
  /// before the release; no stop is locked yet. Decide before releasing.
  static const path = true;
}
