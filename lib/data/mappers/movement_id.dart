/// Sessions used to point at an "exercise", a leftover link to a movement.
/// A movement's exercise has the same number, except these six old doubles.
/// The list is complete: new movements only get unused numbers (migration
/// 0057).
const _movementOfDouble = {42: 1, 43: 2, 45: 4, 60: 59, 61: 59, 75: 41};

/// The movement an old exercise id stands for: phones still hold such ids
/// (cached items, moves marked learnt).
int movementOfOldExercise(int exerciseId) =>
    _movementOfDouble[exerciseId] ?? exerciseId;

/// The movement a stored row or JSON is about, whichever id it carries.
int movementIdOf(Map<String, Object?> json) =>
    (json['movement_id'] as num?)?.toInt() ??
    movementOfOldExercise((json['exercise_id'] as num).toInt());
