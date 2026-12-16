import 'dart:async';
import 'package:meta/meta.dart';
import '../logging/tek_kid_logger.dart';

/// Ordered startup phases modeled after studio-grade mobile boot pipelines.
enum StartupPhase {
  /// Must complete before UI boots (storage, crash hooks, core singletons).
  critical,

  /// Needed before transitioning from splash to the first playable screen.
  firstPlayable,

  /// Non-blocking warm-up tasks (consent, ads, remote config, time sync, push).
  background,
}

/// A single unit of work scheduled during app startup.
class StartupTask {
  final String id;
  final StartupPhase phase;
  final Future<void> Function() run;
  final Duration timeout;
  final bool continueOnError;

  const StartupTask({
    required this.id,
    required this.phase,
    required this.run,
    this.timeout = const Duration(seconds: 8),
    this.continueOnError = true,
  });
}

/// Execution telemetry for a single [StartupTask].
@immutable
class StartupTaskResult {
  final String id;
  final StartupPhase phase;
  final Duration duration;
  final bool succeeded;
  final Object? error;

  const StartupTaskResult({
    required this.id,
    required this.phase,
    required this.duration,
    required this.succeeded,
    this.error,
  });
}

/// Aggregated timing report for an app boot cycle.
@immutable
class StartupReport {
  final Duration criticalDuration;
  final Duration firstPlayableDuration;
  final Duration totalDuration;
  final List<StartupTaskResult> results;

  const StartupReport({
    required this.criticalDuration,
    required this.firstPlayableDuration,
    required this.totalDuration,
    required this.results,
  });

  bool get allSucceeded => results.every((r) => r.succeeded);
}

/// Orchestrates phased app startup with timeouts, non-blocking background
/// warm-up, and per-task timing telemetry.
class StartupCoordinator {
  final TekKidLogger? _logger;
  final List<StartupTask> _tasks = <StartupTask>[];
  final List<StartupTaskResult> _results = <StartupTaskResult>[];

  Duration _criticalDuration = Duration.zero;
  Duration _firstPlayableDuration = Duration.zero;
  Duration _totalDuration = Duration.zero;
  Completer<void>? _backgroundCompleter;

  StartupCoordinator({TekKidLogger? logger}) : _logger = logger;

  /// Registers a task to be executed during its declared [StartupPhase].
  void registerTask(StartupTask task) {
    _tasks.add(task);
  }

  void registerAll(Iterable<StartupTask> tasks) {
    _tasks.addAll(tasks);
  }

  /// Snapshot of all task results collected so far.
  List<StartupTaskResult> get results =>
      List<StartupTaskResult>.unmodifiable(_results);

  /// Future that completes once all [StartupPhase.background] tasks finish.
  Future<void> get backgroundReady =>
      _backgroundCompleter?.future ?? Future<void>.value();

  StartupReport get report => StartupReport(
        criticalDuration: _criticalDuration,
        firstPlayableDuration: _firstPlayableDuration,
        totalDuration: _totalDuration,
        results: results,
      );

  /// Runs [StartupPhase.critical] tasks sequentially so dependencies are ready.
  Future<void> runCritical() async {
    final sw = Stopwatch()..start();
    final tasks = _tasks.where((t) => t.phase == StartupPhase.critical);
    for (final task in tasks) {
      await _executeTask(task);
    }
    sw.stop();
    _criticalDuration = sw.elapsed;
    _totalDuration = _criticalDuration + _firstPlayableDuration;
    _logger?.info(
      'Startup',
      'Critical phase finished in ${_criticalDuration.inMilliseconds}ms',
    );
  }

  /// Runs [StartupPhase.firstPlayable] tasks concurrently and awaits them.
  Future<void> runFirstPlayable() async {
    final sw = Stopwatch()..start();
    final tasks = _tasks.where((t) => t.phase == StartupPhase.firstPlayable);
    await Future.wait(tasks.map(_executeTask));
    sw.stop();
    _firstPlayableDuration = sw.elapsed;
    _totalDuration = _criticalDuration + _firstPlayableDuration;
    _logger?.info(
      'Startup',
      'First-playable phase finished in ${_firstPlayableDuration.inMilliseconds}ms',
    );
  }

  /// Launches [StartupPhase.background] tasks concurrently without blocking.
  Future<void> runBackground() {
    if (_backgroundCompleter != null) {
      return _backgroundCompleter!.future;
    }
    final completer = Completer<void>();
    _backgroundCompleter = completer;

    final sw = Stopwatch()..start();
    final tasks = _tasks.where((t) => t.phase == StartupPhase.background);
    Future.wait(tasks.map(_executeTask)).then((_) {
      sw.stop();
      _totalDuration = _criticalDuration + _firstPlayableDuration + sw.elapsed;
      _logger?.info(
        'Startup',
        'Background phase finished in ${sw.elapsedMilliseconds}ms',
      );
      if (!completer.isCompleted) {
        completer.complete();
      }
    });

    return completer.future;
  }

  Future<void> _executeTask(StartupTask task) async {
    final sw = Stopwatch()..start();
    try {
      await task.run().timeout(task.timeout);
      sw.stop();
      _results.add(
        StartupTaskResult(
          id: task.id,
          phase: task.phase,
          duration: sw.elapsed,
          succeeded: true,
        ),
      );
      _logger?.debug(
        'Startup',
        'Task "${task.id}" (${task.phase.name}) ok in ${sw.elapsedMilliseconds}ms',
      );
    } catch (e, st) {
      sw.stop();
      _results.add(
        StartupTaskResult(
          id: task.id,
          phase: task.phase,
          duration: sw.elapsed,
          succeeded: false,
          error: e,
        ),
      );
      _logger?.error(
        'Startup',
        'Task "${task.id}" (${task.phase.name}) failed after ${sw.elapsedMilliseconds}ms',
        error: e,
        stackTrace: st,
      );
      if (!task.continueOnError) {
        rethrow;
      }
    }
  }
}
