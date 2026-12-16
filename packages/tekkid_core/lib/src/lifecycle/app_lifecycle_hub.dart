import 'dart:async';
import 'package:flutter/widgets.dart';

/// Event emitted when the app moves between foreground and background.
enum TekKidLifecycleTransition {
  resumed,
  backgrounded,
}

/// Centralized app lifecycle observer that tracks foreground sessions and
/// notifies SDK modules (Ads App Open, Analytics, Time Sync, Remote Config).
class AppLifecycleHub with WidgetsBindingObserver {
  final DateTime Function() _now;
  final StreamController<AppLifecycleState> _stateController =
      StreamController<AppLifecycleState>.broadcast();
  final StreamController<TekKidLifecycleTransition> _transitionController =
      StreamController<TekKidLifecycleTransition>.broadcast();

  bool _attached = false;
  bool _disposed = false;
  bool _isInForeground = true;
  int _sessionCount = 1;
  DateTime _sessionStartedAt;
  DateTime? _lastBackgroundedAt;
  Duration _accumulatedForegroundDuration = Duration.zero;
  AppLifecycleState _currentState = AppLifecycleState.resumed;

  AppLifecycleHub({DateTime Function()? nowProvider})
      : _now = nowProvider ?? DateTime.now,
        _sessionStartedAt = (nowProvider ?? DateTime.now)();

  /// Raw Flutter lifecycle state changes.
  Stream<AppLifecycleState> get states => _stateController.stream;

  /// High-level foreground/background transitions.
  Stream<TekKidLifecycleTransition> get transitions =>
      _transitionController.stream;

  AppLifecycleState get currentState => _currentState;
  bool get isInForeground => _isInForeground;
  int get sessionCount => _sessionCount;
  DateTime? get lastBackgroundedAt => _lastBackgroundedAt;

  /// Duration of the currently active foreground session.
  Duration get currentSessionDuration {
    if (!_isInForeground) return Duration.zero;
    final diff = _now().difference(_sessionStartedAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Total foreground time across all sessions in this process run.
  Duration get totalForegroundDuration =>
      _accumulatedForegroundDuration + currentSessionDuration;

  /// Duration spent in background since the last pause, or `Duration.zero`.
  Duration get lastBackgroundDuration {
    final bgAt = _lastBackgroundedAt;
    if (bgAt == null) return Duration.zero;
    final diff = _now().difference(bgAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Attaches this hub to [WidgetsBinding.instance]. Safe to call repeatedly.
  void attach() {
    if (_attached || _disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _attached = true;
  }

  /// Detaches from [WidgetsBinding.instance] without closing streams.
  void detach() {
    if (!_attached) return;
    WidgetsBinding.instance.removeObserver(this);
    _attached = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    handleLifecycleState(state);
  }

  /// Exposed for unit tests and manual forwarding from custom observers.
  void handleLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    _currentState = state;
    if (!_stateController.isClosed) {
      _stateController.add(state);
    }

    if (state == AppLifecycleState.resumed) {
      if (!_isInForeground) {
        _isInForeground = true;
        _sessionCount += 1;
        _sessionStartedAt = _now();
        if (!_transitionController.isClosed) {
          _transitionController.add(TekKidLifecycleTransition.resumed);
        }
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_isInForeground) {
        final elapsed = _now().difference(_sessionStartedAt);
        if (!elapsed.isNegative) {
          _accumulatedForegroundDuration += elapsed;
        }
        _isInForeground = false;
        _lastBackgroundedAt = _now();
        if (!_transitionController.isClosed) {
          _transitionController.add(TekKidLifecycleTransition.backgrounded);
        }
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    detach();
    await _stateController.close();
    await _transitionController.close();
  }
}
