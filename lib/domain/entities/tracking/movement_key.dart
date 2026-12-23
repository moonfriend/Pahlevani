import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';

/// Identifies what a tracked item's reps count toward: its movement, so all
/// sessions that use it add up.
class MovementKey extends Equatable {
  final String value;
  const MovementKey._(this.value);

  factory MovementKey.of(Movement movement) =>
      MovementKey._('m:${movement.id}');

  factory MovementKey.fromValue(String value) => MovementKey._(value);

  @override
  List<Object?> get props => [value];

  @override
  String toString() => value;
}
