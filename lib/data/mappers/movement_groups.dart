import 'package:pahlevani/domain/entities/training_session/movement.dart';

/// `equipment` rows with `movement_equipment` embedded → what each movement
/// needs.
Map<int, List<String>> equipmentByMovement(List<Map<String, dynamic>> rows) {
  final needs = <int, List<String>>{};
  for (final row in rows) {
    for (final link in _embedded(row, 'movement_equipment')) {
      needs
          .putIfAbsent((link['movement_id'] as num).toInt(), () => [])
          .add(row['name'] as String);
    }
  }
  return needs;
}

/// `movement_family` rows with their members embedded → each movement's place.
Map<int, FamilyPlace> familyPlaceByMovement(List<Map<String, dynamic>> rows) =>
    {
      for (final row in rows)
        for (final member in _embedded(row, 'movement_family_member'))
          (member['movement_id'] as num).toInt(): FamilyPlace(
            id: (row['id'] as num).toInt(),
            position: (member['position'] as num).toInt(),
            isMain: member['movement_id'] == row['main_movement_id'],
          ),
    };

Iterable<Map<String, dynamic>> _embedded(
        Map<String, dynamic> row, String table) =>
    (row[table] as List).cast<Map<String, dynamic>>();
