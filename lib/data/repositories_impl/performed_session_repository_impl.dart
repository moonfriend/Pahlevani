import 'dart:async';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/data/datasources/skill/skill_remote_datasource.dart';
import 'package:pahlevani/data/mappers/skill_mapper.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/repositories/auth_repository.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';

/// Sessions live on the device first, so training works offline, and per person,
/// so two people sharing a phone never move each other's skill.
///
/// Stored as JSON in a plain `Box<String>` (no Hive type id), under
/// "person|start time" — the same pair the server recognises one by.
class PerformedSessionRepositoryImpl implements PerformedSessionRepository {
  PerformedSessionRepositoryImpl({
    required SkillRemoteDataSource remote,
    required AuthRepository auth,
  })  : _remote = remote,
        _auth = auth;

  static const boxName = 'performed_sessions';

  final SkillRemoteDataSource _remote;
  final AuthRepository _auth;
  Future<void>? _sending;

  Future<Box<String>> _box() => Hive.openBox<String>(boxName);

  static String _key(String userId, PerformedSession session) =>
      '$userId|${session.startedAt.toUtc().toIso8601String()}';

  @override
  Future<List<PerformedSession>> getSessions() async {
    final userId = _auth.currentUser?.id;
    if (userId == null) return const [];
    return [for (final e in await _entriesOf(userId)) e.session];
  }

  @override
  Future<void> save(PerformedSession session) async {
    final userId = _auth.currentUser?.id;
    if (userId == null) throw StateError('A session needs a signed-in person');
    await (await _box())
        .put(_key(userId, session), _encode(session, waiting: true));
    // Not awaited: the person shouldn't wait for the network.
    unawaited(_send());
  }

  @override
  Future<void> sync() async {
    final userId = _auth.currentUser?.id;
    if (userId == null) return;
    await _send();
    try {
      final entries = await _entriesOf(userId);
      final sent = {
        for (final e in entries)
          if (!e.waiting) e.key
      };
      final fetched = await _fetchUnknown(userId, sent);
      // Signed out or switched while fetching: not this person's list.
      if (_auth.currentUser?.id != userId) return;
      final waiting = {
        for (final e in await _entriesOf(userId))
          if (e.waiting) e.key
      };
      await (await _box())
          .putAll(fetched..removeWhere((key, _) => waiting.contains(key)));
    } catch (e, st) {
      AppLogger.w('Performed sessions not refreshed — keeping the stored ones',
          error: e, stackTrace: st);
    }
  }

  /// The server's sessions, newest first, back to a page this device already
  /// has completely. All of them matter: a skill finished or a stop on the
  /// Path passed long ago must still be so on a new phone. Stored only once
  /// everything is here, so an interrupted fetch can't leave a gap.
  Future<Map<String, String>> _fetchUnknown(
      String userId, Set<String> sent) async {
    final fetched = <String, String>{};
    for (var page = 0;; page++) {
      final rows = await _remote.fetchPerformedSessions(page);
      final onPage = {
        for (final session in rows.map(performedSessionFromRow))
          _key(userId, session): _encode(session, waiting: false)
      };
      fetched.addAll(onPage);
      if (rows.length < performedPageSize || onPage.keys.every(sent.contains)) {
        return fetched;
      }
    }
  }

  /// One sender at a time; a session saved meanwhile is picked up after it.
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
      // The server files a session under whoever is signed in right now.
      if (_auth.currentUser?.id != userId) return;
      try {
        await _remote
            .savePerformedSession(performedSessionToJson(entry.session));
        await (await _box())
            .put(entry.key, _encode(entry.session, waiting: false));
      } catch (e, st) {
        // Stays waiting. Others are still tried: one bad session can't block them.
        AppLogger.w('Session not sent yet', error: e, stackTrace: st);
      }
    }
  }

  Future<List<_StoredSession>> _entriesOf(String userId) async {
    final box = await _box();
    final entries = <_StoredSession>[];
    for (final key in box.keys.cast<String>()) {
      if (!key.startsWith('$userId|')) continue;
      try {
        final json = jsonDecode(box.get(key)!) as Map<String, dynamic>;
        entries.add(_StoredSession(
          key,
          performedSessionFromJson(json['session'] as Map<String, dynamic>),
          waiting: json['waiting'] as bool,
        ));
      } catch (e, st) {
        AppLogger.e('A stored session is unreadable', error: e, stackTrace: st);
      }
    }
    return entries;
  }

  static String _encode(PerformedSession session, {required bool waiting}) =>
      jsonEncode(
          {'waiting': waiting, 'session': performedSessionToJson(session)});
}

class _StoredSession {
  const _StoredSession(this.key, this.session, {required this.waiting});

  final String key;
  final PerformedSession session;

  /// Not on the server yet.
  final bool waiting;
}
