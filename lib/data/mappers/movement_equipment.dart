/// `equipment` rows with `movement_equipment` embedded → what each movement
/// needs.
Map<int, List<String>> equipmentByMovement(List<Map<String, dynamic>> rows) {
  final needs = <int, List<String>>{};
  for (final row in rows) {
    for (final link
        in (row['movement_equipment'] as List).cast<Map<String, dynamic>>()) {
      needs
          .putIfAbsent((link['movement_id'] as num).toInt(), () => [])
          .add(row['name'] as String);
    }
  }
  return needs;
}
