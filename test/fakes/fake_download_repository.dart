import 'dart:async';

import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/entities/download/download_progress.dart';
import 'package:pahlevani/domain/repositories/download_remover.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

/// Reusable fake for [DownloadRepository]. Plan downloads are driven from
/// tests via [planController].
class FakeDownloadRepository implements DownloadRepository, DownloadRemover {
  /// URLs that count as already on the device.
  Set<String> localUrls = {};

  /// When set, downloadPlan streams from this controller (tests drive
  /// progress, completion and errors); otherwise it completes immediately.
  StreamController<DownloadProgress>? planController;
  final List<DownloadPlan> downloadedPlans = [];
  final List<int> markedDownloaded = [];

  @override
  Future<Set<String>> localUrlsIn(DownloadPlan plan) async =>
      plan.urls.intersection(localUrls);

  @override
  Stream<DownloadProgress> downloadPlan(DownloadPlan plan,
      {Map<String, int> knownSizes = const {}}) {
    downloadedPlans.add(plan);
    return planController?.stream ??
        Stream.value(DownloadProgress(
            filesDone: plan.files.length,
            filesTotal: plan.files.length,
            bytesDone: 0,
            bytesTotal: 0));
  }

  @override
  Future<void> markTrainingSessionDownloaded(int sessionId) async =>
      markedDownloaded.add(sessionId);

  Map<int, DownloadStatus> initialStatuses;

  /// What [removeFiles] deleted, and the sessions unmarked since.
  final Set<String> removedUrls = {};
  final List<int> unmarked = [];

  @override
  Future<void> removeFiles(DownloadPlan plan) async {
    removedUrls.addAll(plan.urls);
    localUrls = localUrls.difference(plan.urls);
  }

  @override
  Future<void> unmarkTrainingSessionDownloaded(int sessionId) async {
    unmarked.add(sessionId);
    initialStatuses = {...initialStatuses}..remove(sessionId);
  }

  FakeDownloadRepository({this.initialStatuses = const {}});

  @override
  Future<Map<int, DownloadStatus>> getInitialDownloadStatuses() async =>
      initialStatuses;

  /// Sessions are downloaded before they play, so by default every track's
  /// audio is on the device; tests about missing media override this.
  String? Function(String audioUrl) localAudioPathBuilder = cachedAudioPath;

  @override
  Future<String?> getLocalAudioPath(String audioUrl) async =>
      localAudioPathBuilder(audioUrl);

  @override
  Future<String?> getLocalImagePath(String imageUrl) async => null;

  @override
  Future<String?> getLocalVideoPath(String videoUrl) async => null;
}

/// Where the fakes pretend a recording is cached: `/cached/<its file name>`.
String cachedAudioPath(String audioUrl) =>
    '/cached/${audioUrl.split('/').last}';
