import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';

/// Severity levels for TekKid SDK diagnostics and telemetry breadcrumbs.
enum TekKidLogLevel {
  debug,
  info,
  warning,
  error,
}

/// Immutable log record stored in the ring buffer and streamed to QA tools.
@immutable
class TekKidLogEntry {
  final DateTime timestamp;
  final TekKidLogLevel level;
  final String tag;
  final String message;
  final Object? error;
  final StackTrace? stackTrace;

  const TekKidLogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.error,
    this.stackTrace,
  });

  String formatLine() {
    final ts = timestamp.toIso8601String();
    final lvl = level.name.toUpperCase();
    final errPart = error != null ? ' | error=$error' : '';
    return '[$ts][$lvl][$tag] $message$errPart';
  }
}

/// Central ring-buffered logger shared across all TekKid SDK packages.
class TekKidLogger {
  final int maxEntries;
  final bool consoleOutput;
  final DateTime Function() _now;
  final ListQueue<TekKidLogEntry> _buffer = ListQueue<TekKidLogEntry>();
  final StreamController<TekKidLogEntry> _streamController =
      StreamController<TekKidLogEntry>.broadcast();

  TekKidLogLevel minLevel;
  bool _disposed = false;

  TekKidLogger({
    this.maxEntries = 500,
    this.consoleOutput = kDebugMode,
    this.minLevel = TekKidLogLevel.debug,
    DateTime Function()? nowProvider,
  }) : _now = nowProvider ?? DateTime.now;

  /// Stream of newly emitted log entries (useful for QA overlay / Crashlytics breadcrumbs).
  Stream<TekKidLogEntry> get stream => _streamController.stream;

  /// Snapshot of buffered log entries from oldest to newest.
  List<TekKidLogEntry> get entries => List<TekKidLogEntry>.unmodifiable(_buffer);

  void debug(String tag, String message) =>
      log(TekKidLogLevel.debug, tag, message);

  void info(String tag, String message) =>
      log(TekKidLogLevel.info, tag, message);

  void warning(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      log(
        TekKidLogLevel.warning,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
      );

  void error(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      log(
        TekKidLogLevel.error,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
      );

  void log(
    TekKidLogLevel level,
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (_disposed || level.index < minLevel.index) return;

    final entry = TekKidLogEntry(
      timestamp: _now(),
      level: level,
      tag: tag,
      message: message,
      error: error,
      stackTrace: stackTrace,
    );

    if (maxEntries > 0) {
      while (_buffer.length >= maxEntries) {
        _buffer.removeFirst();
      }
      _buffer.addLast(entry);
    }

    if (consoleOutput) {
      debugPrint(entry.formatLine());
    }

    if (!_streamController.isClosed) {
      _streamController.add(entry);
    }
  }

  void clear() {
    _buffer.clear();
  }

  Future<void> dispose() async {
    _disposed = true;
    await _streamController.close();
  }
}
