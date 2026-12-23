import 'package:collection/collection.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';

/// The Library's cards: every movement that has something to learn from (see
/// [Movement.hasLearningContent]), a family as one card, its main move. Those
/// with a learning video come first, then the rest; each group sorted by name.
List<Movement> libraryMoves(Iterable<Movement> movements) => [
      for (final movement in movements)
        if (movement.family == null && movement.hasLearningContent) movement,
      ..._versions(movements).map(_representative),
    ]..sort((a, b) {
        if (a.hasLearningVideo != b.hasLearningVideo) {
          return a.hasLearningVideo ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

/// The easier and harder versions behind a [libraryMoves] card, easiest
/// first, by the id of the card's movement. Only cards with a choice.
Map<int, List<Movement>> libraryVersions(Iterable<Movement> movements) => {
      for (final versions in _versions(movements))
        if (versions.length > 1) _representative(versions).id: versions,
    };

/// The learnable movements of each family, easiest first.
Iterable<List<Movement>> _versions(Iterable<Movement> movements) => movements
    .where((m) => m.family != null && m.hasLearningContent)
    .groupListsBy((m) => m.family!.id)
    .values
    .map((family) => family.sortedBy<num>((m) => m.family!.position));

/// The main move; the easiest version while there is nothing to learn the
/// main move from.
Movement _representative(List<Movement> versions) =>
    versions.firstWhereOrNull((m) => m.family!.isMain) ?? versions.first;
