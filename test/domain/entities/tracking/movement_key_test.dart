import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/tracking/movement_key.dart';

void main() {
  test('counts in history from before keep adding up', () {
    // 'm:42' is how histories on phones already name movement 42.
    expect(MovementKey.of(const Movement(id: 42, name: 'Shena')),
        MovementKey.fromValue('m:42'));
  });
}
