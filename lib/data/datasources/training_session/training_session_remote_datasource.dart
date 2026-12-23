import 'package:pahlevani/data/datasources/supabase_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Abstract interface for remote training_session data operations.
abstract class TrainingSessionRemoteDataSource {
  Future<List<Map<String, dynamic>>> fetchTrainingSessionsTable();
  Future<List<Map<String, dynamic>>> fetchTrainingSessionItemTable();
  Future<List<Map<String, dynamic>>> fetchMovementTable();
  Future<List<Map<String, dynamic>>> fetchMovementInfoTable();

  /// Equipment with the movements that need it embedded, and families with
  /// their members embedded (migration 0059); empty on a database without.
  Future<List<Map<String, dynamic>>> fetchEquipment();
  Future<List<Map<String, dynamic>>> fetchMovementFamilies();

  /// Trainer-only (RLS: supabase/migrations/0014_session_assignment.sql).
  /// A real remote write — this is what makes an assigned session actually
  /// reach the trainee's device, unlike saveTrainingSession()/
  /// updateTrainingSession(), which are intentionally local-only.
  Future<void> upsertTrainingSession(Map<String, dynamic> row);

  /// Deletes existing rows for [sessionId] then inserts [items] — the same
  /// replace-in-place semantics as the local
  /// TrainingSessionRepositoryImpl._saveItemDetails().
  Future<void> replaceTrainingSessionItems(
      int sessionId, List<Map<String, dynamic>> items);

  /// Assigns [sessionId] to [traineeUserId]. Upserts on the
  /// (session_id, trainee_user_id) unique constraint — re-assigning the
  /// same trainee is a no-op rather than a duplicate row or an error.
  Future<void> insertSessionAssignment({
    required int sessionId,
    required String traineeUserId,
    required String trainerId,
  });

  Future<List<Map<String, dynamic>>> fetchSessionAssignments(int sessionId);
}

/// Implementation of [TrainingSessionRemoteDataSource] using Supabase.
class TrainingSessionRemoteDataSourceImpl
    implements TrainingSessionRemoteDataSource {
  final SupabaseClient _client;

  TrainingSessionRemoteDataSourceImpl({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  @override
  Future<List<Map<String, dynamic>>> fetchTrainingSessionsTable() async {
    try {
      final response = await _client.from('training_session').select();
      return List<Map<String, dynamic>>.from(
          response.cast<Map<String, dynamic>>());
    } catch (e) {
      throw Exception('Failed to fetch training_sessions table: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTrainingSessionItemTable() async {
    try {
      final response = await _client.from('training_session_item').select();
      return List<Map<String, dynamic>>.from(
          response.cast<Map<String, dynamic>>());
    } catch (e) {
      throw Exception('Failed to fetch training_session_items table: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchMovementTable() async {
    try {
      final response = await _client.from('movement').select();
      return List<Map<String, dynamic>>.from(
          response.cast<Map<String, dynamic>>());
    } catch (e) {
      throw Exception('Failed to fetch movement table: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchMovementInfoTable() async {
    try {
      final response = await _client.from('movement_info').select();
      return List<Map<String, dynamic>>.from(
          response.cast<Map<String, dynamic>>());
    } catch (e) {
      throw Exception('Failed to fetch movement_info table: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchEquipment() => _emptyIfMissing(_client
      .from('equipment')
      .select('name, movement_equipment(movement_id)'));

  @override
  Future<List<Map<String, dynamic>>> fetchMovementFamilies() => _emptyIfMissing(
      // Two foreign keys link these tables, so the one to follow is named.
      _client.from('movement_family').select('id, main_movement_id, '
          'movement_family_member!movement_family_member_family_id_fkey'
          '(movement_id, position)'));

  Future<List<Map<String, dynamic>>> _emptyIfMissing(
      Future<List<Map<String, dynamic>>> rows) async {
    try {
      return await rows;
    } on PostgrestException catch (e) {
      if (!isMissingTableError(e)) rethrow;
      return const [];
    }
  }

  @override
  Future<void> upsertTrainingSession(Map<String, dynamic> row) async {
    try {
      await _client.from('training_session').upsert(row);
    } catch (e) {
      throw Exception('Failed to upsert training_session: $e');
    }
  }

  @override
  Future<void> replaceTrainingSessionItems(
      int sessionId, List<Map<String, dynamic>> items) async {
    try {
      await _client
          .from('training_session_item')
          .delete()
          .eq('training_session_id', sessionId);
      if (items.isNotEmpty) {
        await _client.from('training_session_item').insert(items);
      }
    } catch (e) {
      throw Exception('Failed to replace training_session_item rows: $e');
    }
  }

  @override
  Future<void> insertSessionAssignment({
    required int sessionId,
    required String traineeUserId,
    required String trainerId,
  }) async {
    try {
      await _client.from('session_assignments').upsert({
        'session_id': sessionId,
        'trainee_user_id': traineeUserId,
        'assigned_by_trainer_id': trainerId,
      }, onConflict: 'session_id,trainee_user_id');
    } catch (e) {
      throw Exception('Failed to assign session to trainee: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchSessionAssignments(
      int sessionId) async {
    try {
      final response = await _client
          .from('session_assignments')
          .select()
          .eq('session_id', sessionId);
      return List<Map<String, dynamic>>.from(
          response.cast<Map<String, dynamic>>());
    } catch (e) {
      throw Exception('Failed to fetch session assignments: $e');
    }
  }
}
