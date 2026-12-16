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

  /// Semantic tags used for one-shot category suppression (e.g. `activity`).
  final Set<String> tags;

  /// When `true`, displaying this popup halts the remainder of the current
  /// `drain()` pass so lower-priority popups remain deferred for a later trigger.
  final bool stopDrainAfterShow;

  const PopupRequest({
    required this.id,
    required this.priority,
    required this.show,
    this.canShow,
    this.tags = const <String>{},
    this.stopDrainAfterShow = false,
  });
}

/// Coordinates sequential, priority-ordered popups so modals (Daily Rewards,
/// Seasonal Events, Weekly Report, Rate Us, Offers) never overlap or interrupt
/// protected gameplay/victory flows.
class PopupQueueManager {
  final int maxPopupsPerDrain;
  final TekKidLogger? _logger;
  final List<PopupRequest> _queue = <PopupRequest>[];
  final Set<String> _shownThisSession = <String>{};
  final Set<String> _activeFlows = <String>{};
  final Set<String> _suppressedTagsOnce = <String>{};

  bool Function()? _canPresent;
  bool _isShowing = false;

  PopupQueueManager({
    this.maxPopupsPerDrain = 3,
    bool Function()? canPresent,
    TekKidLogger? logger,
  })  : _canPresent = canPresent,
        _logger = logger;

  bool get isShowing => _isShowing;
  bool get hasActiveFlow => _activeFlows.isNotEmpty;
  bool get isBusy => _isShowing || _activeFlows.isNotEmpty;
  int get pendingCount => _queue.length;
  Set<String> get shownThisSession => Set<String>.unmodifiable(_shownThisSession);
  Set<String> get activeFlows => Set<String>.unmodifiable(_activeFlows);
  Set<String> get suppressedTagsOnce =>
      Set<String>.unmodifiable(_suppressedTagsOnce);

  /// Installs a global gate checked before dequeuing or presenting any popup.
  void setPresentationGate(bool Function()? gate) {
    _canPresent = gate;
  }

  /// Clears the presentation gate only if [gate] is still the active callback,
  /// preventing an outgoing route's `dispose()` from clearing a new route's gate.
  void clearPresentationGate(bool Function() gate) {
    if (identical(_canPresent, gate)) {
      _canPresent = null;
    }
  }

  /// Acquires an exclusive flow lock (e.g. `victory`, `play_sheet`, `tutorial`)
  /// that suppresses queued popups without discarding them.
  void beginFlow(String flowId) {
    if (flowId.isEmpty) return;
    if (_activeFlows.add(flowId)) {
      _logger?.debug('PopupQueue', 'Begin flow "$flowId"');
    }
  }

  /// Releases a previously acquired flow lock.
  void endFlow(String flowId) {
    if (_activeFlows.remove(flowId)) {
      _logger?.debug('PopupQueue', 'End flow "$flowId"');
    }
  }

  /// Runs [action] while holding [flowId], releasing it automatically on finish
  /// or error.
  Future<T> runExclusiveFlow<T>(
    String flowId,
    Future<T> Function() action,
  ) async {
    beginFlow(flowId);
    try {
      return await action();
    } finally {
      endFlow(flowId);
    }
  }

  /// Marks [tag] to be skipped on the next eligible [drain] pass.
  ///
  /// Suppression is NOT consumed if [drain] is deferred by an active flow lock
  /// or presentation gate.
  void suppressTagOnce(String tag) {
    if (tag.isEmpty) return;
    if (_suppressedTagsOnce.add(tag)) {
      _logger?.debug('PopupQueue', 'Suppress tag once: "$tag"');
    }
  }

  bool isTagSuppressed(String tag) => _suppressedTagsOnce.contains(tag);

  void clearSuppressedTags() {
    _suppressedTagsOnce.clear();
  }

  /// Enqueues [request] if its id is not already queued or shown this session.
  ///
  /// Set [replaceExisting] to `true` to replace a pending queued request with
  /// the same [PopupRequest.id].
  void enqueue(
    PopupRequest request, {
    bool allowRepeatInSession = false,
    bool replaceExisting = false,
  }) {
    if (!allowRepeatInSession && _shownThisSession.contains(request.id)) {
      return;
    }
    final existingIndex = _queue.indexWhere((r) => r.id == request.id);
    if (existingIndex != -1) {
      if (!replaceExisting) {
        return;
      }
      _queue.removeAt(existingIndex);
    }
    _queue.add(request);
    _queue.sort((a, b) => b.priority.compareTo(a.priority));
  }

  /// Displays eligible queued popups one-by-one in descending priority order.
  Future<int> drain({int? maxPopups}) async {
    final limit = maxPopups ?? maxPopupsPerDrain;
    if (limit <= 0) return 0;

    if (_isShowing) {
      _logger?.debug('PopupQueue', 'Drain skipped: already showing a popup');
      return 0;
    }
    if (hasActiveFlow) {
      _logger?.debug(
        'PopupQueue',
        'Drain deferred: activeFlows=$_activeFlows',
      );
      return 0;
    }
    if (_canPresent != null && !_canPresent!()) {
      _logger?.debug('PopupQueue', 'Drain deferred: presentation gate closed');
      return 0;
    }

    final suppressedTags = Set<String>.from(_suppressedTagsOnce);
    _suppressedTagsOnce.clear();

    _isShowing = true;
    var displayed = 0;

    try {
      while (_queue.isNotEmpty && displayed < limit) {
        if (hasActiveFlow || (_canPresent != null && !_canPresent!())) {
          _logger?.debug(
            'PopupQueue',
            'Drain paused mid-cycle (activeFlows=$_activeFlows)',
          );
          break;
        }
        final next = _queue.removeAt(0);
        if (suppressedTags.isNotEmpty &&
            next.tags.any(suppressedTags.contains)) {
          _logger?.debug(
            'PopupQueue',
            'Skipped "${next.id}" (suppressedTags=$suppressedTags)',
          );
          continue;
        }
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
        if (next.stopDrainAfterShow) {
          _logger?.debug(
            'PopupQueue',
            'Stopped drain after "${next.id}" (stopDrainAfterShow=true)',
          );
          break;
        }
      }
    } finally {
      _isShowing = false;
    }

    return displayed;
  }

  /// Allows [id] to be enqueued again without [allowRepeatInSession].
  void forgetShown(String id) {
    _shownThisSession.remove(id);
  }

  /// Clears queued items only.
  void clear() {
    _queue.clear();
  }

  /// Clears queued items, shown-in-session history, active flow locks, and
  /// one-shot tag suppressions while keeping the current presentation gate.
  void resetSession() {
    _queue.clear();
    _shownThisSession.clear();
    _activeFlows.clear();
    _suppressedTagsOnce.clear();
  }
}
