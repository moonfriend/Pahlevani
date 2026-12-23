import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';

/// A ready-to-render aggregate for the UI (read model).
class ItemDetail {
  final TrainingItem item;
  final Movement movement;
  const ItemDetail({required this.item, required this.movement});
}

class SessionDetail {
  final TrainingSession session;
  final List<ItemDetail> items; // ordered by position
  const SessionDetail({required this.session, required this.items});
}
