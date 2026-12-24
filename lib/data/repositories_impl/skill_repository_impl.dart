import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/data/datasources/skill/skill_remote_datasource.dart';
import 'package:pahlevani/data/mappers/skill_mapper.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/repositories/skill_repository.dart';

/// Keeps the skills on the device as the server's JSON, in a plain
/// `Box<String>` like the usage events: no Hive adapter or type id needed.
class SkillRepositoryImpl implements SkillRepository {
  SkillRepositoryImpl({required SkillRemoteDataSource remote})
      : _remote = remote;

  static const boxName = 'skills';
  static const _allKey = 'all';

  final SkillRemoteDataSource _remote;
  Map<int, Skill>? _skills;

  @override
  Future<Map<int, Skill>> getSkills() async {
    final loaded = _skills;
    if (loaded != null) return loaded;
    final stored = (await Hive.openBox<String>(boxName)).get(_allKey) ?? '[]';
    try {
      return _skills = _parse(jsonDecode(stored) as List);
    } catch (e, st) {
      // Only a copy of the server's skills; the next sync replaces it.
      AppLogger.e('Stored skills are unreadable', error: e, stackTrace: st);
      return const {};
    }
  }

  @override
  Future<void> sync() async {
    try {
      final rows = await _remote.fetchSkills();
      _skills = _parse(rows);
      await (await Hive.openBox<String>(boxName))
          .put(_allKey, jsonEncode(rows));
    } catch (e, st) {
      AppLogger.w('Skills not refreshed — keeping the stored ones',
          error: e, stackTrace: st);
    }
  }

  static Map<int, Skill> _parse(List<dynamic> rows) => {
        for (final skill
            in rows.map((r) => skillFromRow(r as Map<String, dynamic>)))
          skill.id: skill,
      };
}
