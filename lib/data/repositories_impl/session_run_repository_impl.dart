import 'dart:async';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/data/datasources/progression/progression_remote_datasource.dart';
import 'package:pahlevani/data/mappers/progression_mapper.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/repositories/auth_repository.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';

/// Runs live on the device first, so training works offline, and per person,
/// so two people sharing a phone never move each other's ladder.
///
/// Stored as JSON in a plain `Box<String>` (no Hive type id), under
/// "person|finish time" — the same pair the server recognises a run by.
class SessionRunRepositoryImpl implements SessionRunRepository {
  SessionRunRepositoryImpl({
    required ProgressionRemoteDataSource remote,
    required AuthRepository auth,
  })  : _remote = remote,
        _auth = auth;

  static const boxName = 'session_runs';

  final ProgressionRemoteDataSource _remote;
  final AuthRepository _auth;
  Future<void>? _sending;

  Future<Box<String>> _box() => Hive.openBox<String>(boxName);

  static String _key(String userId, SessionRun run) =>
      '$userId|${run.completedAt.toUtc().toIso8601String()}';

  @override
  Future<List<SessionRun>> getRuns() async {
    final userId = _auth.currentUser?.id;
    if (userId == null) return const [];
    return [for (final e in await _entriesOf(userId)) e.run];
  }

  @override
  Future<void> save(SessionRun run) async {
    final userId = _auth.currentUser?.id;
    if (userId == null) throw StateError('A run needs a signed-in person');
    await (await _box()).put(_key(userId, run), _encode(run, waiting: true));
    // Not awaited: the person shouldn't wait for the network.
    unawaited(_send());
  }

  @override
  Future<void> sync() async {
    final userId = _auth.currentUser?.id;
    if (userId == null) return;
    await _send();
    try {
      final rows = await _remote.fetchRuns();
      // Signed out or switched while fetching: not this person's list.
      if (_auth.currentUser?.id != userId) return;
      final box = await _box();
      final waiting = {
        for (final e in await _entriesOf(userId))
          if (e.waiting) e.key
      };
      final fetched = {
        for (final run in rows.map(runFromRow))
          _key(userId, run): _encode(run, waiting: false)
      }..removeWhere((key, _) => waiting.contains(key));
      await box.putAll(fetched);
    } catch (e, st) {
      AppLogger.w('Runs not refreshed — keeping the stored ones',
          error: e, stackTrace: st);
    }
  }

  /// One sender at a time; a run saved meanwhile is picked up after it.
  Future<void> _send() async {
    while (_sending != null) {
      await _sending;
    }
    final sending = _sending = _sendWaiting();
    try {
      await sending;
    } finally {
      _sending = null;
    }
  }

  Future<void> _sendWaiting() async {
    final userId = _auth.currentUser?.id;
    if (userId == null) return;
    for (final entry in await _entriesOf(userId)) {
      if (!entry.waiting) continue;
      // The server files a run under whoever is signed in right now.
      if (_auth.currentUser?.id != userId) return;
      try {
        await _remote.saveRun(runToJson(entry.run));
        await (await _box()).put(entry.key, _encode(entry.run, waiting: false));
      } catch (e, st) {
        // Stays waiting. Others are still tried: one bad run can't block them.
        AppLogger.w('Run not sent yet', error: e, stackTrace: st);
      }
    }
  }

  Future<List<_StoredRun>> _entriesOf(String userId) async {
    final box = await _box();
    final entries = <_StoredRun>[];
    for (final key in box.keys.cast<String>()) {
      if (!key.startsWith('$userId|')) continue;
      try {
        final json = jsonDecode(box.get(key)!) as Map<String, dynamic>;
        entries.add(_StoredRun(
          key,
          runFromJson(json['run'] as Map<String, dynamic>),
          waiting: json['waiting'] as bool,
        ));
      } catch (e, st) {
        AppLogger.e('A stored run is unreadable', error: e, stackTrace: st);
      }
    }
    return entries;
  }

  static String _encode(SessionRun run, {required bool waiting}) =>
      jsonEncode({'waiting': waiting, 'run': runToJson(run)});
}

class _StoredRun {
  const _StoredRun(this.key, this.run, {required this.waiting});

  final String key;
  final SessionRun run;

  /// Not on the server yet.
  final bool waiting;
}
