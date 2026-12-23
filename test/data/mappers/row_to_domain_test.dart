import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/data/dtos/movement_info_row.dart';
import 'package:pahlevani/data/dtos/movement_row.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/dtos/training_session_row.dart';
import 'package:pahlevani/data/mappers/row_to_domain.dart';
import 'package:pahlevani/domain/entities/training_session/move_variation.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';

void main() {
  group('mapMovement', () {
    test('carries the name, type and media, with the video anchor', () {
      final move = mapMovement(MovementRow(
        id: 10,
        name: 'Shena',
        titleFa: 'شنا',
        typeId: 4,
        mediaType: 'video',
        mediaSrc: 'shena.mp4',
        mediaPoster: 'shena.jpg',
        videoAnchorMs: 900,
      ));
      expect((move.id, move.name, move.titleFa), (10, 'Shena', 'شنا'));
      expect(move.movementTypeId, 4);
      expect((move.media.type, move.media.src), ('video', 'shena.mp4'));
      expect((move.media.poster, move.media.videoAnchorMs), ('shena.jpg', 900));
    });

    test('carries the learning content when there is any', () {
      final move = mapMovement(
        MovementRow(id: 10, name: 'Shena', mediaType: 'none'),
        info: MovementInfoRow(
          movementId: 10,
          description: 'How to perform the move…',
          videoUrl: 'https://r2/clip.mp4',
          cues: const ['Back straight'],
          steps: const ['Lower slowly'],
          variations: const [MoveVariation(name: 'Knee shena', reps: 12)],
        ),
      );
      expect(move.description, 'How to perform the move…');
      expect(move.videoUrl, 'https://r2/clip.mp4');
      expect(move.cues, ['Back straight']);
      expect(move.steps, ['Lower slowly']);
      expect(
          move.variations, const [MoveVariation(name: 'Knee shena', reps: 12)]);
    });

    test('without learning content it does not show up as learnable', () {
      expect(
          mapMovement(MovementRow(id: 10, name: 'Shena', mediaType: 'none'))
              .hasLearningContent,
          isFalse);
    });
  });

  // ---------- mapSession ----------

  group('mapSession', () {
    TrainingSessionRow row({
      int id = 1,
      String? title,
      String? description,
      int? difficulty,
      DateTime? createdAt,
    }) =>
        TrainingSessionRow(
          id: id,
          title: title,
          description: description,
          difficulty: difficulty,
          createdAt: createdAt,
        );

    test('maps id, title, description, difficulty', () {
      final s = mapSession(
          row(id: 5, title: 'My Session', description: 'Desc', difficulty: 3));
      expect(s.id, 5);
      expect(s.title, 'My Session');
      expect(s.description, 'Desc');
      expect(s.difficulty, 3);
    });

    test('carries the Home slot and the meel flag', () {
      final s = mapSession(
          TrainingSessionRow(id: 1, homePosition: 1, needsMeel: true));
      expect(s.homePosition, 1);
      expect(s.needsMeel, isTrue);
    });

    test('defaults title to Sample Session when null', () {
      final s = mapSession(row(title: null));
      expect(s.title, 'Sample Session');
    });

    test('defaults description to Description when null', () {
      final s = mapSession(row(description: null));
      expect(s.description, 'Description');
    });

    test('defaults difficulty to 5 when null', () {
      final s = mapSession(row(difficulty: null));
      expect(s.difficulty, 5);
    });

    test('preserves createdAt', () {
      final dt = DateTime(2024, 1, 15);
      final s = mapSession(row(createdAt: dt));
      expect(s.createdAt, dt);
    });
  });

  // ---------- mapItem ----------

  group('mapItem', () {
    TrainingItemRow item({
      int sessionId = 1,
      int movementId = 10,
      int position = 0,
      int repsToDo = 3,
      bool isTracked = false,
    }) =>
        TrainingItemRow(
          trainingSessionId: sessionId,
          movementId: movementId,
          position: position,
          repsToDo: repsToDo,
          isTracked: isTracked,
        );

    test('an item keeps its database id when it moves in the session', () {
      TrainingItemRow at(int position) => TrainingItemRow.fromJson({
            'id': 812,
            'training_session_id': 3,
            'movement_id': 10,
            'position': position,
          });
      expect(mapItem(at(0)).id, 812);
      expect(mapItem(at(5)).id, 812);
    });

    test('without a database id, items of a session still differ', () {
      final ids = [for (var i = 0; i < 3; i++) mapItem(item(position: i)).id];
      expect(ids.toSet(), hasLength(3));
    });

    test('maps sessionId, movementId, position', () {
      final it = mapItem(item(sessionId: 7, movementId: 42, position: 3));
      expect(it.sessionId, 7);
      expect(it.movementId, 42);
      expect(it.position, 3);
    });

    test('prescription is RepsPresc with repsToDo count', () {
      final it = mapItem(item(repsToDo: 8));
      expect(it.prescription, isA<RepsPresc>());
      expect((it.prescription as RepsPresc).count, 8);
    });

    test('maps isTracked from the row', () {
      final it = mapItem(item(isTracked: true));
      expect(it.isTracked, isTrue);
    });

    test('isTracked defaults to false when the row has none', () {
      final it = mapItem(item());
      expect(it.isTracked, isFalse);
    });
  });
}
