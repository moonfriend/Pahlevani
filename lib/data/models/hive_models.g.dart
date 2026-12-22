// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'hive_models.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class HiveTrainingSessionAdapter extends TypeAdapter<HiveTrainingSession> {
  @override
  final int typeId = 0;

  @override
  HiveTrainingSession read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HiveTrainingSession(
      id: fields[0] as int,
      title: fields[1] as String,
      description: fields[2] as String,
      difficulty: fields[3] as int,
      createdAt: fields[4] as DateTime?,
      isUserCreated: fields[5] as bool,
      titleFa: fields[6] as String?,
      isPublic: fields[7] as bool?,
      deprecatedAssignedToUserId: fields[8] as String?,
      ownerTrainerId: fields[9] as String?,
      homePosition: fields[10] as int?,
      needsMeel: fields[11] == null ? false : fields[11] as bool,
    );
  }

  @override
  void write(BinaryWriter writer, HiveTrainingSession obj) {
    writer
      ..writeByte(12)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.description)
      ..writeByte(3)
      ..write(obj.difficulty)
      ..writeByte(4)
      ..write(obj.createdAt)
      ..writeByte(5)
      ..write(obj.isUserCreated)
      ..writeByte(6)
      ..write(obj.titleFa)
      ..writeByte(7)
      ..write(obj.isPublic)
      ..writeByte(8)
      ..write(obj.deprecatedAssignedToUserId)
      ..writeByte(9)
      ..write(obj.ownerTrainerId)
      ..writeByte(10)
      ..write(obj.homePosition)
      ..writeByte(11)
      ..write(obj.needsMeel);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiveTrainingSessionAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class HiveExerciseAdapter extends TypeAdapter<HiveExercise> {
  @override
  final int typeId = 1;

  @override
  HiveExercise read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HiveExercise(
      id: fields[0] as int,
      name: fields[1] as String,
      position: fields[5] as int,
      repetitions: fields[6] as int?,
      titleFa: fields[8] as String?,
      gloss: fields[9] as String?,
      mediaType: fields[10] as String?,
      mediaSrc: fields[11] as String?,
      mediaPoster: fields[12] as String?,
      movementId: fields[13] as int?,
      description: fields[14] as String?,
      videoUrl: fields[15] as String?,
      videoAnchorMs: fields[17] as int?,
      movementTypeId: fields[18] as int?,
      cues: (fields[19] as List?)?.cast<String>(),
      steps: (fields[20] as List?)?.cast<String>(),
      variationsJson: fields[21] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, HiveExercise obj) {
    writer
      ..writeByte(17)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(5)
      ..write(obj.position)
      ..writeByte(6)
      ..write(obj.repetitions)
      ..writeByte(8)
      ..write(obj.titleFa)
      ..writeByte(9)
      ..write(obj.gloss)
      ..writeByte(10)
      ..write(obj.mediaType)
      ..writeByte(11)
      ..write(obj.mediaSrc)
      ..writeByte(12)
      ..write(obj.mediaPoster)
      ..writeByte(13)
      ..write(obj.movementId)
      ..writeByte(14)
      ..write(obj.description)
      ..writeByte(15)
      ..write(obj.videoUrl)
      ..writeByte(17)
      ..write(obj.videoAnchorMs)
      ..writeByte(18)
      ..write(obj.movementTypeId)
      ..writeByte(19)
      ..write(obj.cues)
      ..writeByte(20)
      ..write(obj.steps)
      ..writeByte(21)
      ..write(obj.variationsJson);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiveExerciseAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class HiveTrainingSessionItemAdapter
    extends TypeAdapter<HiveTrainingSessionItem> {
  @override
  final int typeId = 2;

  @override
  HiveTrainingSessionItem read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HiveTrainingSessionItem(
      trainingSessionId: fields[0] as int,
      itemId: fields[1] as int,
      position: fields[2] as int,
      repsToDo: fields[3] as int,
      isTracked: fields[4] == null ? false : fields[4] as bool,
      kind: fields[5] as String?,
      progressionId: fields[6] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, HiveTrainingSessionItem obj) {
    writer
      ..writeByte(7)
      ..writeByte(0)
      ..write(obj.trainingSessionId)
      ..writeByte(1)
      ..write(obj.itemId)
      ..writeByte(2)
      ..write(obj.position)
      ..writeByte(3)
      ..write(obj.repsToDo)
      ..writeByte(4)
      ..write(obj.isTracked)
      ..writeByte(5)
      ..write(obj.kind)
      ..writeByte(6)
      ..write(obj.progressionId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiveTrainingSessionItemAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class HiveSessionCompletionRecordAdapter
    extends TypeAdapter<HiveSessionCompletionRecord> {
  @override
  final int typeId = 3;

  @override
  HiveSessionCompletionRecord read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HiveSessionCompletionRecord(
      id: fields[0] as String,
      sessionId: fields[1] as int,
      sessionTitle: fields[2] as String,
      completedAtMillis: fields[3] as int,
      movementCounts: (fields[4] as Map).cast<String, int>(),
      movementNames: (fields[5] as Map).cast<String, String>(),
    );
  }

  @override
  void write(BinaryWriter writer, HiveSessionCompletionRecord obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.sessionId)
      ..writeByte(2)
      ..write(obj.sessionTitle)
      ..writeByte(3)
      ..write(obj.completedAtMillis)
      ..writeByte(4)
      ..write(obj.movementCounts)
      ..writeByte(5)
      ..write(obj.movementNames);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiveSessionCompletionRecordAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
