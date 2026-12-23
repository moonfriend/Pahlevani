import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';

/// What a session needs, worked out from the moves it plays today (a ladder
/// may change them), each once and by name. Watching a Learn video needs
/// nothing.
List<String> sessionEquipment(
        Iterable<TrainingItem> items, Map<int, Movement> movementsById) =>
    {
      for (final item in items)
        if (!item.isLearn) ...?movementsById[item.movementId]?.equipment,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
