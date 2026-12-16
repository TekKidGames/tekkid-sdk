import 'package:tekkid_core/tekkid_core.dart';

/// A queued modal/popup request managed by [PopupQueueManager].
class PopupRequest {
  final String id;

  /// Higher numbers show first (e.g. LevelUp=100, DailyReward=80, Event=60, RateUs=40).
  final int priority;

  /// Optional predicate checked right before displaying the popup.
  final bool Function()? canShow;

  /// Displays the popup and completes once the user dismisses it.
  final Future<void> Function() show;

  const PopupRequest({
    required this.id,
    required this.priority,
    required this.show,
    this.canShow,
  });
}

/// Coordinates sequential, priority-ordered popups so modals (Daily Rewards,
/// Seasonal Events, Weekly Report, Rate Us, Offers) never overlap on launch.
class PopupQueueManager {
  final int maxPopupsPerDrain;
  final TekKidLogger? _logger;
  final List<PopupRequest> _queue = <PopupRequest>[];
  final Set<String> _shownThisSession = <String>{};

  bool _isShowing = false;

  PopupQueueManager({
    this.maxPopupsPerDrain = 3,
    TekKidLogger? logger,
  }) : _logger = logger;

  bool get isShowing => _isShowing;
  int get pendingCount => _queue.length;
  Set<String> get shownThisSession => Set<String>.unmodifiable(_shownThisSession);

  /// Enqueues [request] if its id is not already queued or shown this session.
  void enqueue(PopupRequest request, {bool allowRepeatInSession = false}) {
    if (!allowRepeatInSession && _shownThisSession.contains(request.id)) {
      return;
    }
    if (_queue.any((r) => r.id == request.id)) {
      return;
    }
    _queue.add(request);
    _queue.sort((a, b) => b.priority.compareTo(a.priority));
  }

  /// Displays eligible queued popups one-by-one in descending priority order.
  Future<int> drain() async {
    if (_isShowing) return 0;
    _isShowing = true;
    var displayed = 0;

    try {
      while (_queue.isNotEmpty && displayed < maxPopupsPerDrain) {
        final next = _queue.removeAt(0);
        if (next.canShow != null && !next.canShow!()) {
          _logger?.debug('PopupQueue', 'Skipped "${next.id}" (canShow=false)');
          continue;
        }
        _logger?.info(
          'PopupQueue',
          'Showing "${next.id}" (priority=${next.priority})',
        );
        _shownThisSession.add(next.id);
        await next.show();
        displayed += 1;
      }
    } finally {
      _isShowing = false;
    }

    return displayed;
  }

  void clear() {
    _queue.clear();
  }
}
