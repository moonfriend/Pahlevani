/// Features built but switched off for release 1 (the curated first
/// product, 2026-10-14). Each switch is the one place its feature is hidden;
/// flip it back to `true` to bring the feature back. See
/// `docs/hidden_features.md` for what else each feature needs.
abstract final class ReleaseFeatures {
  /// The Progress tab (shamseh, calendar, counted moves).
  static const progressTab = false;

  /// Lighter/Harder on the learning card (the move's variations). Hidden
  /// until the variations' content is ready; the card shows the session's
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

  /// Progression ladders and Learn items (migrations 0055/0056). Off, the
  /// sessions that use them are hidden. A build switch rather than a plain
  /// constant so a test build can turn it on without a code change:
  /// `--dart-define=PROGRESSION=true`.
  static const progression = bool.fromEnvironment('PROGRESSION');
}
