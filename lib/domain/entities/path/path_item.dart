/// One checklist entry on a [PathNode] — a training session (done
/// [SessionPathItem.repeatCount] times), a video, or a quote. `id` is the
/// real `path_node_item.id` and is what progress (`path_item_progress`) keys off.
sealed class PathItem {
  const PathItem();

  int get id;

  /// How often the item has to be done to count as done: a session its
  /// [SessionPathItem.repeatCount] times (at least once), anything else once.
  int get requiredCount => switch (this) {
        SessionPathItem(:final repeatCount) =>
          repeatCount < 1 ? 1 : repeatCount,
        VideoPathItem() || QuotePathItem() => 1,
      };
}

class SessionPathItem extends PathItem {
  @override
  final int id;
  final int trainingSessionId;
  final int repeatCount;

  const SessionPathItem({
    required this.id,
    required this.trainingSessionId,
    required this.repeatCount,
  });
}

class VideoPathItem extends PathItem {
  @override
  final int id;
  final String url;
  final String? title;

  const VideoPathItem({required this.id, required this.url, this.title});
}

class QuotePathItem extends PathItem {
  @override
  final int id;
  final String text;
  final String? author;

  const QuotePathItem({required this.id, required this.text, this.author});
}
