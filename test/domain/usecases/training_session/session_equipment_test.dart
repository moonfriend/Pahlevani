import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/usecases/training_session/session_equipment.dart';

TrainingItem _item(int movementId,
        {TrainingItemKind kind = TrainingItemKind.exercise}) =>
    TrainingItem(
        id: movementId,
        sessionId: 1,
        movementId: movementId,
        position: movementId,
        kind: kind,
        prescription: const RepsPresc(10));

void main() {
  const movements = {
    1: Movement(id: 1, name: 'Sang', equipment: ['Sang']),
    2: Movement(id: 2, name: 'Meel Giri', equipment: ['Meel']),
    3: Movement(id: 3, name: 'Meel Bazi', equipment: ['Meel']),
    4: Movement(id: 4, name: 'Shena'),
  };

  test('everything its moves need, each once, by name', () {
    expect(
        sessionEquipment([_item(1), _item(2), _item(3), _item(4)], movements),
        ['Meel', 'Sang']);
    expect(sessionEquipment([_item(4)], movements), isEmpty);
  });

  test('watching a Learn video needs nothing', () {
    expect(
        sessionEquipment(
            [_item(4), _item(2, kind: TrainingItemKind.learn)], movements),
        isEmpty);
  });
}
