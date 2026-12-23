import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/usecases/library/library_moves.dart';

Movement _ex(int id, String name, {String? description = 'How'}) =>
    Movement(id: id, name: name, description: description);

void main() {
  test('sorted by name, ignoring case', () {
    final moves = libraryMoves([
      _ex(1, 'vorod'),
      _ex(2, 'Charkh'),
      _ex(3, 'Meel'),
    ]);
    expect(moves.map((e) => e.name), ['Charkh', 'Meel', 'vorod']);
  });

  test('only moves with a video or explanation text', () {
    final moves = libraryMoves([
      _ex(1, 'Text'),
      _ex(2, 'Nothing', description: null),
      const Movement(
          id: 3,
          name: 'Video',
          media: MovementMedia(type: 'video', src: 'https://x/v.mp4')),
      const Movement(id: 4, name: 'Edu', videoUrl: 'https://x/e.mp4'),
    ]);
    expect(moves.map((e) => e.name), ['Edu', 'Text', 'Video']);
  });

  test('moves with a learning video come first, then the rest, by name', () {
    final moves = libraryMoves([
      _ex(1, 'Charkh'),
      const Movement(id: 2, name: 'Vorod', videoUrl: 'https://x/v.mp4'),
      _ex(3, 'Anjam'),
      const Movement(id: 4, name: 'Meel', videoUrl: 'https://x/m.mp4'),
    ]);
    expect(moves.map((e) => e.name), ['Meel', 'Vorod', 'Anjam', 'Charkh']);
  });
}
