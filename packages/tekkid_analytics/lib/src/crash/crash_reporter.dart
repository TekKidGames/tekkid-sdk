import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:tekkid_core/tekkid_core.dart';

/// Unified crash reporting contract across platforms and unit tests.
abstract class CrashReporter {
  Future<void> recordError(
    Object exception,
    StackTrace? stack, {
    String? reason,
    bool fatal = false,
  });

  Future<void> recordFlutterError(FlutterErrorDetails details);

  Future<void> logBreadcrumb(String message);

  Future<void> setCustomKey(String key, Object value);

  Future<void> setUserIdentifier(String identifier);

  Future<void> setCollectionEnabled(bool enabled);

  /// Installs global `FlutterError.onError` and `PlatformDispatcher.instance.onError`
  /// hooks and optionally forwards [TekKidLogger] entries as breadcrumbs.
  StreamSubscription<TekKidLogEntry>? installGlobalHandlers({
    TekKidLogger? logger,
  });
}

/// Recorded crash entry for testing and QA inspection.
@immutable
class RecordedCrash {
  final Object exception;
  final StackTrace? stack;
  final String? reason;
  final bool fatal;

  const RecordedCrash({
    required this.exception,
    this.stack,
    this.reason,
    this.fatal = false,
  });
}

/// In-memory [CrashReporter] used on Web and in unit tests.
class InMemoryCrashReporter implements CrashReporter {
  final List<RecordedCrash> crashes = <RecordedCrash>[];
  final List<String> breadcrumbs = <String>[];
  final Map<String, Object> customKeys = <String, Object>{};
  String? userIdentifier;
  bool collectionEnabled = true;

  @override
  Future<void> recordError(
    Object exception,
    StackTrace? stack, {
    String? reason,
    bool fatal = false,
  }) async {
    if (!collectionEnabled) return;
    crashes.add(
      RecordedCrash(
        exception: exception,
        stack: stack,
        reason: reason,
        fatal: fatal,
      ),
    );
  }

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) async {
    await recordError(
      details.exception,
      details.stack,
      reason: details.context?.toDescription(),
      fatal: true,
    );
  }

  @override
  Future<void> logBreadcrumb(String message) async {
    breadcrumbs.add(message);
  }

  @override
  Future<void> setCustomKey(String key, Object value) async {
    customKeys[key] = value;
  }

  @override
  Future<void> setUserIdentifier(String identifier) async {
    userIdentifier = identifier;
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    collectionEnabled = enabled;
  }

  @override
  StreamSubscription<TekKidLogEntry>? installGlobalHandlers({
    TekKidLogger? logger,
  }) {
    if (logger == null) return null;
    return logger.stream.listen((entry) {
      unawaited(logBreadcrumb(entry.formatLine()));
    });
  }
}

/// Production crash reporter backed by `firebase_crashlytics`.
///
/// Automatically becomes a safe no-op on Web (where Crashlytics is unsupported)
/// or before Firebase is initialized.
class FirebaseCrashReporter implements CrashReporter {
  final FirebaseCrashlytics? _injected;

  FirebaseCrashReporter({FirebaseCrashlytics? crashlytics})
      : _injected = crashlytics;

  FirebaseCrashlytics? get _client {
    if (_injected != null) return _injected;
    if (kIsWeb || Firebase.apps.isEmpty) return null;
    return FirebaseCrashlytics.instance;
  }

  @override
  Future<void> recordError(
    Object exception,
    StackTrace? stack, {
    String? reason,
    bool fatal = false,
  }) async {
    final client = _client;
    if (client == null) return;
    await client.recordError(
      exception,
      stack,
      reason: reason,
      fatal: fatal,
    );
  }

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) async {
    final client = _client;
    if (client == null) return;
    await client.recordFlutterFatalError(details);
  }

  @override
  Future<void> logBreadcrumb(String message) async {
    final client = _client;
    if (client == null) return;
    await client.log(message);
  }

  @override
  Future<void> setCustomKey(String key, Object value) async {
    final client = _client;
    if (client == null) return;
    await client.setCustomKey(key, value);
  }

  @override
  Future<void> setUserIdentifier(String identifier) async {
    final client = _client;
    if (client == null) return;
    await client.setUserIdentifier(identifier);
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    final client = _client;
    if (client == null) return;
    await client.setCrashlyticsCollectionEnabled(enabled);
  }

  @override
  StreamSubscription<TekKidLogEntry>? installGlobalHandlers({
    TekKidLogger? logger,
  }) {
    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      unawaited(recordFlutterError(details));
      previousFlutterError?.call(details);
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(recordError(error, stack, fatal: true));
      return previousPlatformError?.call(error, stack) ?? true;
    };

    if (logger == null) return null;
    return logger.stream.listen((entry) {
      if (entry.level.index >= TekKidLogLevel.info.index) {
        unawaited(logBreadcrumb(entry.formatLine()));
      }
    });
  }
}
