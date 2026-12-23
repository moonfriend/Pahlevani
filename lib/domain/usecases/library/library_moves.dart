import 'package:pahlevani/domain/entities/training_session/movement.dart';

/// The Library's moves: every movement that has something to learn from (see
/// [Movement.hasLearningContent]). Those with a learning video come first,
/// then the rest; each group sorted by name.
List<Movement> libraryMoves(Iterable<Movement> movements) =>
    movements.where((e) => e.hasLearningContent).toList()
      ..sort((a, b) {
        if (a.hasLearningVideo != b.hasLearningVideo) {
          return a.hasLearningVideo ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
