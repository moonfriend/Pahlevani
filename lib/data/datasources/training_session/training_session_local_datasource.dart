// Focus: Primarily concerned with managing the files and download status of training sessions.
// Responsibilities:
// Knowing which training sessions have been downloaded (using SharedPreferences to store a list of IDs).
// Determining the file system paths for storing downloaded training session content (e.g., audio files, videos, PDFs associated with a session).
// Handling the actual download process of these files (using Dio).
// Checking if session directories exist.
// Deleting session directories and their contents.

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/app_logger.dart';

/// Abstract interface for local training_session data operations (status, files).
abstract class TrainingSessionLocalDataSource {
  static const String _downloadedTrainingSessionsKey =
      'downloaded_training_sessions';

  /// Retrieves the list of IDs for training_sessions marked as downloaded.
  Future<List<String>> getDownloadedTrainingSessionIds();

  /// Saves the list of IDs for downloaded training_sessions.
  Future<void> saveDownloadedTrainingSessionIds(List<String> ids);

  /// Gets the expected local directory path for a given training_session ID.
  /// Legacy — pre-shared-cache downloads land here; only used to clean up
  /// the directory when a session is deleted. New downloads use
  /// [getMediaCacheDirectoryPath] instead, since audio/image files are
  /// shared across whichever sessions reference the same exercise.
  Future<String> getTrainingSessionDirectoryPath(int trainingSessionid);

  /// Shared, content-addressed cache directory for all downloaded audio and
  /// image files — flat, not nested per session, so the same exercise
  /// downloaded for one session is reused by every other session that
  /// references it.
  Future<String> getMediaCacheDirectoryPath();

  /// Checks if the directory for a given training_session ID exists.
  Future<bool> trainingSessionDirectoryExists(int trainingSessionid);

  /// Deletes the local directory and files for a given training_session ID.
  Future<void> deleteTrainingSessionDirectory(int trainingSessionid);

  /// Downloads a file from a URL to a specific local path, reporting progress.
  Future<void> downloadFile(
      String url, String savePath, Function(int, int) onReceiveProgress,
      {CancelToken? cancelToken});

  /// gets all Training Sessions from the local storage
  Future<List<Map<String, dynamic>>> getTrainingSessionsTable();

  /// Fetches all Exercises from the local storage
  Future<List<Map<String, dynamic>>> getExerciseTable();

  /// Fetches all training_session_items from the local storage
  Future<List<Map<String, dynamic>>> getTrainingSessionItemTable();
}

/// Implementation of [TrainingSessionLocalDataSource] using SharedPreferences, path_provider, and Dio.
class TrainingSessionLocalDataSourceImpl
    implements TrainingSessionLocalDataSource {
  final Dio dio;

  /// How often a broken download is retried before giving up.
  final DownloadRetryPolicy retryPolicy;

  /// Resolves when the app is in the foreground. Android blocks a
  /// backgrounded app's network, so a retry there would only fail again.
  final Future<void> Function() _waitUntilForeground;

  SharedPreferences? _prefs;
  String? _localDirectoryPath;

  TrainingSessionLocalDataSourceImpl({
    required this.dio,
    this.retryPolicy = const DownloadRetryPolicy(),
    Future<void> Function()? waitUntilForeground,
  }) : _waitUntilForeground = waitUntilForeground ?? _alwaysForeground;

  static Future<void> _alwaysForeground() async {}

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<String> _getBaseDirectory() async {
    return _localDirectoryPath ??=
        (await getApplicationDocumentsDirectory()).path;
  }

  @override
  Future<List<String>> getDownloadedTrainingSessionIds() async {
    final prefs = await _getPrefs();
    return prefs.getStringList(
            TrainingSessionLocalDataSource._downloadedTrainingSessionsKey) ??
        [];
  }

  @override
  Future<void> saveDownloadedTrainingSessionIds(List<String> ids) async {
    final prefs = await _getPrefs();
    await prefs.setStringList(
        TrainingSessionLocalDataSource._downloadedTrainingSessionsKey, ids);
  }

  @override
  Future<String> getTrainingSessionDirectoryPath(int trainingSessionid) async {
    final baseDir = await _getBaseDirectory();
    return '$baseDir/training_session_$trainingSessionid';
  }

  @override
  Future<String> getMediaCacheDirectoryPath() async {
    final baseDir = await _getBaseDirectory();
    return '$baseDir/media_cache';
  }

  @override
  Future<bool> trainingSessionDirectoryExists(int trainingSessionid) async {
    final dirPath = await getTrainingSessionDirectoryPath(trainingSessionid);
    return await Directory(dirPath).exists();
  }

  @override
  Future<void> deleteTrainingSessionDirectory(int trainingSessionid) async {
    final dirPath = await getTrainingSessionDirectoryPath(trainingSessionid);
    final directory = Directory(dirPath);
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  /// Downloads [url] to [savePath], or throws.
  ///
  /// The media cache treats any file at [savePath] as complete and never
  /// fetches it again, so nothing may appear there unless it is the whole,
  /// genuine file:
  ///   • only a 2xx response is accepted — an error page (R2 answers a missing
  ///     key with a non-empty XML body) must never be saved as media;
  ///   • bytes go to `<savePath>.part` and are renamed into place only once
  ///     complete — a crash or kill mid-download leaves just the `.part`;
  ///   • [cancelToken] stops the transfer (the `.part` is removed).
  ///
  /// A connection that breaks mid-transfer (Android cuts a backgrounded
  /// app's network) is retried per [retryPolicy], after the app is back in
  /// the foreground, asking only for the missing bytes. If it still fails,
  /// the `.part` is kept so the next attempt resumes from it.
  @override
  Future<void> downloadFile(
      String url, String savePath, Function(int, int) onReceiveProgress,
      {CancelToken? cancelToken}) async {
    final part = File('$savePath.part');
    await part.parent.create(recursive: true);
    dio.options.connectTimeout ??= const Duration(seconds: 30);

    for (var attempt = 1;; attempt++) {
      try {
        await _downloadOnce(url, part, onReceiveProgress, cancelToken);
        break;
      } catch (e) {
        final retry = _isTransient(e) && attempt < retryPolicy.maxAttempts;
        if (!_isTransient(e)) await _deleteQuietly(part);
        if (!retry) rethrow;
        AppLogger.w('Download broke (attempt $attempt), resuming: $url — $e');
        await Future<void>.delayed(retryPolicy.delayBefore(attempt));
        await _waitUntilForeground();
        if (cancelToken?.isCancelled ?? false) {
          await _deleteQuietly(part);
          rethrow;
        }
      }
    }

    if (!await part.exists() || await part.length() == 0) {
      await _deleteQuietly(part);
      throw Exception('Downloaded file is empty: $url');
    }
    await part.rename(savePath);
  }

  /// One request: resumes [part] with a Range request when it holds bytes.
  /// A server that ignores the range (200) or answers the wrong range gets
  /// a clean restart, never bytes appended at the wrong place.
  Future<void> _downloadOnce(String url, File part,
      Function(int, int) onReceiveProgress, CancelToken? cancelToken) async {
    final have = await part.exists() ? await part.length() : 0;
    final response = await dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: true,
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Accept': '*/*',
          'User-Agent': 'Pahlevani/1.0',
          if (have > 0) 'Range': 'bytes=$have-',
        },
        validateStatus: (status) =>
            status != null &&
            ((status >= 200 && status < 300) || (have > 0 && status == 416)),
      ),
    );
    final body = response.data!;

    final status = response.statusCode;
    if (status == 416 ||
        (status == 206 && _rangeStart(response.headers) != have)) {
      // Our part doesn't match what the server has: start over.
      await body.stream.drain<void>().catchError((_) {});
      await _deleteQuietly(part);
      throw const _RestartDownload();
    }

    final offset = status == 206 ? have : 0;
    final total = body.contentLength < 0 ? -1 : offset + body.contentLength;
    final sink =
        part.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
    var received = offset;
    try {
      await for (final chunk in body.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total != -1) onReceiveProgress(received, total); // -1: unknown
      }
    } finally {
      await sink.close();
    }
    if (total != -1 && received != total) {
      throw const _RestartDownload(truncated: true);
    }
  }

  static int? _rangeStart(Headers headers) {
    final range = headers.value('content-range'); // "bytes 100-199/200"
    final match = RegExp(r'bytes (\d+)-').firstMatch(range ?? '');
    return match == null ? null : int.parse(match.group(1)!);
  }

  /// Network trouble worth another try; not a missing file or a cancel.
  static bool _isTransient(Object e) {
    if (e is _RestartDownload || e is SocketException || e is HttpException) {
      return true;
    }
    if (e is! DioException) return false;
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError ||
      DioExceptionType.unknown =>
        true,
      DioExceptionType.badResponse =>
        (e.response?.statusCode ?? 0) >= 500, // server hiccup
      DioExceptionType.cancel || DioExceptionType.badCertificate => false,
    };
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  Future<List<Map<String, dynamic>>> getExerciseTable() async {
    // TODO: implement getExerciseTable using a real local database like sqflite or isar
    // For now, returning an empty list as a placeholder.
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> getTrainingSessionItemTable() async {
    // TODO: implement getTrainingSessionItemTable using a real local database
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> getTrainingSessionsTable() async {
    // TODO: implement getTrainingSessionsTable using a real local database
    return [];
  }
}

/// Retry budget for one file: [maxAttempts] tries in total, waiting
/// [baseDelay], then twice that, and so on, between them.
class DownloadRetryPolicy {
  const DownloadRetryPolicy({
    this.maxAttempts = 4,
    this.baseDelay = const Duration(seconds: 1),
  });

  final int maxAttempts;
  final Duration baseDelay;

  /// Wait after failed attempt number [attempt] (1-based).
  Duration delayBefore(int attempt) => baseDelay * (1 << (attempt - 1));
}

/// The transfer must start again (or continue) — a retryable condition.
class _RestartDownload implements Exception {
  const _RestartDownload({this.truncated = false});
  final bool truncated;

  @override
  String toString() => truncated
      ? 'Connection ended before the whole file arrived'
      : 'Partial file does not match the server; starting over';
}
