import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:pahlevani/data/mappers/movement_id.dart';
import 'package:pahlevani/data/dtos/movement_info_row.dart';
import 'package:pahlevani/data/models/hive_type_ids.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/move_variation.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/entities/tracking/movement_key.dart';
import 'package:pahlevani/domain/entities/tracking/session_completion_record.dart';
import 'package:pahlevani/domain/entities/tracking/tracked_movement_count.dart';

part 'hive_models.g.dart';

///
@HiveType(typeId: HiveTypeIds.trainingSession)
class HiveTrainingSession extends HiveObject {
  @HiveField(0)
  final int id;

  @HiveField(1)
  final String title;

  @HiveField(2)
  final String description;

  @HiveField(3)
  final int difficulty;

  @HiveField(4)
  final DateTime? createdAt;

  @HiveField(5)
  final bool isUserCreated;

  @HiveField(6)
  final String? titleFa;

  // Nullable so the adapter safely reads null for boxes written before
  // these fields existed (session-assignment) — null isPublic means
  // "predates the column," always the public catalog it always was.
  @HiveField(7)
  final bool? isPublic;

  // Dead — the single-assignee design (session_assignments' predecessor)
  // this held is gone. Never reuse index 8 for anything else: a real crash
  // (a differently-typed value from an older schema landing here) is
  // exactly what taught us that lesson. Always null going forward.
  @HiveField(8)
  final String? deprecatedAssignedToUserId;

  /// The trainer who authored this private session, if any. Same
  /// underlying field (index 9) as the pre-redesign assignedByTrainerId —
  /// only the Dart-side name changed, so old boxes still read correctly.
  @HiveField(9)
  final String? ownerTrainerId;

  /// Home's slot (migration 0043). Nullable: older boxes read null.
  @HiveField(10)
  final int? homePosition;

  // Field 11 formerly held needsMeel: equipment belongs to the movement now.
  // Never reuse.

  HiveTrainingSession({
    required this.id,
    required this.title,
    required this.description,
    required this.difficulty,
    this.createdAt,
    this.isUserCreated = false,
    this.titleFa,
    this.isPublic,
    this.deprecatedAssignedToUserId,
    this.ownerTrainerId,
    this.homePosition,
  });

  factory HiveTrainingSession.fromJson(Map<String, dynamic> json) {
    return HiveTrainingSession(
      id: json['id'] as int,
      title: json['title'] as String,
      description: json['description'] as String,
      difficulty: json['difficulty'] as int,
      createdAt: json['created_at'] == null
          ? null
          : DateTime.parse(json['created_at'] as String),
      isUserCreated: json['is_user_created'] as bool? ?? false,
      titleFa: json['title_fa'] as String?,
      isPublic: json['is_public'] as bool? ?? true,
      ownerTrainerId: json['owner_trainer_id'] as String?,
      homePosition: (json['home_position'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'difficulty': difficulty,
        if (createdAt != null) 'created_at': createdAt?.toIso8601String(),
        'is_user_created': isUserCreated,
        if (titleFa != null) 'title_fa': titleFa,
        'is_public': isPublic ?? true,
        if (ownerTrainerId != null) 'owner_trainer_id': ownerTrainerId,
        if (homePosition != null) 'home_position': homePosition,
      };

  factory HiveTrainingSession.fromDomain(TrainingSession s) {
    return HiveTrainingSession(
      id: s.id,
      title: s.title,
      description: s.description,
      difficulty: s.difficulty,
      createdAt: s.createdAt,
      isUserCreated: s.isUserCreated,
      titleFa: s.titleFa,
      isPublic: s.isPublic,
      ownerTrainerId: s.ownerTrainerId,
      homePosition: s.homePosition,
    );
  }

  TrainingSession toDomain() {
    return TrainingSession(
      id: id,
      title: title,
      titleFa: titleFa,
      description: description,
      difficulty: difficulty,
      createdAt: createdAt,
      isUserCreated: isUserCreated,
      isPublic: isPublic ?? true,
      ownerTrainerId: ownerTrainerId,
      homePosition: homePosition,
    );
  }
}

@HiveType(typeId: HiveTypeIds.movement)
class HiveMovement extends HiveObject {
  @HiveField(0)
  final int id;

  @HiveField(1)
  final String name;

  // Fields 9 and 13 formerly held gloss and movementId (this is the
  // movement now). Fields 2/3/4/7 formerly held author/type/audioFileUrl/durationSeconds —
  // removed when the legacy per-exercise Morshed/audio columns were dropped
  // (migration 0034_drop_legacy_exercise_audio_columns.sql). Never reuse
  // these indices; stale bytes at them are simply never dereferenced by
  // HiveMovementAdapter.read().

  @HiveField(5)
  final int position;

  @HiveField(6)
  final int? repetitions;

  @HiveField(8)
  final String? titleFa;

  @HiveField(10)
  final String? mediaType;

  @HiveField(11)
  final String? mediaSrc;

  @HiveField(12)
  final String? mediaPoster;

  // Nullable so the adapter safely reads null for boxes written before these
  // fields existed (per-move info page content — from movement_info).
  @HiveField(14)
  final String? description;

  @HiveField(15)
  final String? videoUrl;

  // Field 16 formerly held audioAnchorMs (exercise.audio_anchor_ms) —
  // removed alongside the other legacy audio columns above. Never reuse.

  @HiveField(17)
  final int? videoAnchorMs;

  // Nullable so the adapter safely reads null for boxes written before this
  // field existed (musician-audio-catalog feature — see migration
  // 0022_musician_audio_tracks.sql).
  @HiveField(18)
  final int? movementTypeId;

  // Kashi learning content (migration 0042). Nullable so boxes written
  // before these fields existed read as "no content".
  @HiveField(19)
  final List<String>? cues;

  @HiveField(20)
  final List<String>? steps;

  /// Variations as JSON text rather than a nested Hive type: a small,
  /// read-only list doesn't justify spending a type ID and an adapter.
  @HiveField(21)
  final String? variationsJson;

  // Equipment and family (migration 0059). Nullable: boxes written before
  // read as "none".
  @HiveField(22)
  final List<String>? equipment;

  @HiveField(23)
  final int? familyId;

  @HiveField(24)
  final int? familyPosition;

  @HiveField(25)
  final bool? isFamilyMain;

  HiveMovement({
    required this.id,
    required this.name,
    this.position = 0,
    this.repetitions,
    this.titleFa,
    this.mediaType,
    this.mediaSrc,
    this.mediaPoster,
    this.description,
    this.videoUrl,
    this.videoAnchorMs,
    this.movementTypeId,
    this.cues,
    this.steps,
    this.variationsJson,
    this.equipment,
    this.familyId,
    this.familyPosition,
    this.isFamilyMain,
  });

  // audioFileUrl/durationSeconds/audioAnchorMs are deliberately not cached
  // here: fromDomain is only ever called on the raw (un-resolved) Movement —
  // the resolved-per-Morshed version built by _withResolvedAudio() is
  // transient/player-only — so those fields would always be null anyway.
  factory HiveMovement.fromDomain(Movement e) => HiveMovement(
        id: e.id,
        name: e.name,
        repetitions: e.repetitionsDefault,
        titleFa: e.titleFa,
        mediaType: e.media.type,
        mediaSrc: e.media.src,
        mediaPoster: e.media.poster,
        description: e.description,
        videoUrl: e.videoUrl,
        videoAnchorMs: e.media.videoAnchorMs,
        movementTypeId: e.movementTypeId,
        cues: e.cues,
        steps: e.steps,
        equipment: e.equipment,
        familyId: e.family?.id,
        familyPosition: e.family?.position,
        isFamilyMain: e.family?.isMain,
        variationsJson: e.variations.isEmpty
            ? null
            : jsonEncode([
                for (final v in e.variations)
                  {'name': v.name, 'level': v.level, 'reps': v.reps}
              ]),
      );

  Movement toDomain() => Movement(
        id: id,
        name: name,
        titleFa: titleFa,
        repetitionsDefault: repetitions ?? 1,
        description: description,
        videoUrl: videoUrl,
        movementTypeId: movementTypeId,
        cues: cues ?? const [],
        steps: steps ?? const [],
        variations: _decodeVariations(variationsJson),
        equipment: equipment ?? const [],
        family: familyId == null
            ? null
            : FamilyPlace(
                id: familyId!,
                position: familyPosition ?? 0,
                isMain: isFamilyMain ?? false),
        media: MovementMedia(
          type: mediaType ?? 'none',
          src: mediaSrc,
          poster: mediaPoster,
          videoAnchorMs: videoAnchorMs,
        ),
      );
}

/// A corrupt cache entry costs only the variations, never the whole move.
List<MoveVariation> _decodeVariations(String? json) {
  if (json == null) return const [];
  try {
    return parseMoveVariations(jsonDecode(json));
  } on FormatException {
    return const [];
  }
}

@HiveType(typeId: HiveTypeIds.trainingSessionItem)
class HiveTrainingSessionItem extends HiveObject {
  @HiveField(0)
  final int trainingSessionId; // it doesn't really need it todo: remove
  @HiveField(1)
  final int itemId;
  @HiveField(2)
  final int position;
  @HiveField(3)
  final int repsToDo;

  // Trainer-set "count this item's reps toward movement history" toggle —
  // see migration 0017. Defaults false so boxes written before this field
  // existed read correctly (Hive fills a bool field's absence with its
  // default, not null).
  @HiveField(4, defaultValue: false)
  final bool isTracked;

  // Migration 0055. Nullable: boxes written before read "a plain exercise".
  @HiveField(5)
  final String? kind;
  @HiveField(6)
  final int? progressionId;

  /// The item's id in the database (migration 0057); null for a session
  /// that only exists on this phone.
  @HiveField(7)
  final int? rowId;

  HiveTrainingSessionItem({
    required this.trainingSessionId,
    required this.itemId,
    required this.position,
    required this.repsToDo,
    this.isTracked = false,
    this.kind,
    this.progressionId,
    this.rowId,
  });

  factory HiveTrainingSessionItem.fromJson(Map<String, dynamic> json) =>
      HiveTrainingSessionItem(
        trainingSessionId: json['training_session_id'] as int,
        itemId: movementIdOf(json),
        position: json['position'] as int,
        repsToDo: json['reps_to_do'] as int,
        isTracked: json['is_tracked'] as bool? ?? false,
        kind: json['kind'] as String?,
        progressionId: (json['progression_id'] as num?)?.toInt(),
        rowId: (json['id'] as num?)?.toInt(),
      );

  TrainingItem toDomain() => TrainingItem(
        id: rowId ?? unsavedItemId(position),
        sessionId: trainingSessionId,
        movementId: movementOfOldExercise(itemId),
        position: position,
        prescription: RepsPresc(repsToDo),
        isTracked: isTracked,
        kind: TrainingItemKind.parse(kind),
        progressionId: progressionId,
      );

  Map<String, dynamic> toJson() => {
        if (rowId != null) 'id': rowId,
        'training_session_id': trainingSessionId,
        'movement_id': itemId,
        'position': position,
        'reps_to_do': repsToDo,
        'is_tracked': isTracked,
        if (kind != null) 'kind': kind,
        if (progressionId != null) 'progression_id': progressionId,
      };
}

/// One completed play-through of a training session, recorded locally right
/// after the player's completion screen appears. `movementCounts`/
/// `movementNames` only hold entries for movements actually tracked in
/// that session, keyed by [MovementKey.value].
@HiveType(typeId: HiveTypeIds.sessionCompletionRecord)
class HiveSessionCompletionRecord extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final int sessionId;

  // Snapshot at completion time — the session itself may be edited or
  // deleted later, but the history entry should still read sensibly.
  @HiveField(2)
  final String sessionTitle;

  @HiveField(3)
  final int completedAtMillis;

  @HiveField(4)
  final Map<String, int> movementCounts;

  // Snapshot of each movement's display name at record time — a parallel
  // map (rather than a nested object) so this stays a plain Hive-friendly
  // Map<String, primitive> like every other field here.
  @HiveField(5)
  final Map<String, String> movementNames;

  HiveSessionCompletionRecord({
    required this.id,
    required this.sessionId,
    required this.sessionTitle,
    required this.completedAtMillis,
    required this.movementCounts,
    required this.movementNames,
  });

  factory HiveSessionCompletionRecord.fromDomain(SessionCompletionRecord r) =>
      HiveSessionCompletionRecord(
        id: r.id,
        sessionId: r.sessionId,
        sessionTitle: r.sessionTitle,
        completedAtMillis: r.completedAt.millisecondsSinceEpoch,
        movementCounts: {
          for (final entry in r.movementCounts) entry.key.value: entry.count,
        },
        movementNames: {
          for (final entry in r.movementCounts)
            entry.key.value: entry.displayName,
        },
      );

  SessionCompletionRecord toDomain() => SessionCompletionRecord(
        id: id,
        sessionId: sessionId,
        sessionTitle: sessionTitle,
        completedAt: DateTime.fromMillisecondsSinceEpoch(completedAtMillis),
        movementCounts: [
          for (final entry in movementCounts.entries)
            TrackedMovementCount(
              key: MovementKey.fromValue(entry.key),
              displayName: movementNames[entry.key] ?? entry.key,
              count: entry.value,
            ),
        ],
      );
}
