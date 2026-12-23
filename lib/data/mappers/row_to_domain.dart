import 'package:pahlevani/data/dtos/movement_info_row.dart';
import 'package:pahlevani/data/dtos/movement_row.dart';
import 'package:pahlevani/data/dtos/training_item_row.dart';
import 'package:pahlevani/data/dtos/training_session_row.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';

/// Maps a movement row, with its learning content when it has any.
Movement mapMovement(
  MovementRow r, {
  MovementInfoRow? info,
  List<String> equipment = const [],
  FamilyPlace? family,
}) =>
    Movement(
      id: r.id,
      name: r.name,
      titleFa: r.titleFa,
      description: info?.description,
      videoUrl: info?.videoUrl,
      cues: info?.cues ?? const [],
      steps: info?.steps ?? const [],
      variations: info?.variations ?? const [],
      movementTypeId: r.typeId,
      equipment: equipment,
      family: family,
      media: MovementMedia(
        type: r.mediaType,
        src: r.mediaSrc,
        poster: r.mediaPoster,
        videoAnchorMs: r.videoAnchorMs,
      ),
    );

TrainingSession mapSession(TrainingSessionRow r) => TrainingSession(
      id: r.id,
      title: r.title ?? 'Sample Session',
      titleFa: r.titleFa,
      description: r.description ?? 'Description',
      difficulty: r.difficulty ?? 5,
      createdAt: r.createdAt,
      isPublic: r.isPublic ?? true,
      ownerTrainerId: r.ownerTrainerId,
      homePosition: r.homePosition,
    );

/// Your schema only exposes `reps_to_do`. If you later add time-based items,
/// extend TrainingItemRow and map to TimePresc when appropriate.
TrainingItem mapItem(TrainingItemRow r) => TrainingItem(
      id: r.id ?? unsavedItemId(r.position),
      sessionId: r.trainingSessionId,
      movementId: r.movementId,
      position: r.position,
      prescription: RepsPresc(r.repsToDo),
      isTracked: r.isTracked,
      kind: TrainingItemKind.parse(r.kind),
      progressionId: r.progressionId,
    );
