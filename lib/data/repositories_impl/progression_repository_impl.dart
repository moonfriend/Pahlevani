import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/data/datasources/progression/progression_remote_datasource.dart';
import 'package:pahlevani/data/mappers/progression_mapper.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/repositories/progression_repository.dart';

/// Keeps the ladders on the device as the server's JSON, in a plain
/// `Box<String>` like the usage events: no Hive adapter or type id needed.
class ProgressionRepositoryImpl implements ProgressionRepository {
  ProgressionRepositoryImpl({required ProgressionRemoteDataSource remote})
      : _remote = remote;

  static const boxName = 'progressions';
  static const _allKey = 'all';

  final ProgressionRemoteDataSource _remote;
  Map<int, Progression>? _ladders;

  @override
  Future<Map<int, Progression>> getLadders() async {
    final loaded = _ladders;
    if (loaded != null) return loaded;
    final stored = (await Hive.openBox<String>(boxName)).get(_allKey) ?? '[]';
    try {
      return _ladders = _parse(jsonDecode(stored) as List);
    } catch (e, st) {
      // Only a copy of the server's ladders; the next sync replaces it.
      AppLogger.e('Stored ladders are unreadable', error: e, stackTrace: st);
      return const {};
    }
  }

  @override
  Future<void> sync() async {
    try {
      final rows = await _remote.fetchLadders();
      _ladders = _parse(rows);
      await (await Hive.openBox<String>(boxName))
          .put(_allKey, jsonEncode(rows));
    } catch (e, st) {
      AppLogger.w('Ladders not refreshed — keeping the stored ones',
          error: e, stackTrace: st);
    }
  }

  static Map<int, Progression> _parse(List<dynamic> rows) => {
        for (final ladder
            in rows.map((r) => progressionFromRow(r as Map<String, dynamic>)))
          ladder.id: ladder,
      };
}
