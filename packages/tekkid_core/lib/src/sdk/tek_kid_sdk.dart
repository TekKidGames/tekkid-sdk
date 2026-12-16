import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../consent/consent_coordinator.dart';
import '../lifecycle/app_lifecycle_hub.dart';
import '../logging/tek_kid_logger.dart';
import '../startup/startup_coordinator.dart';
import '../storage/key_value_store.dart';
import '../storage/tek_kid_database.dart';
import '../time/server_time_service.dart';

/// Deployment environment for TekKid SDK configuration and QA tooling.
enum TekKidEnvironment {
  development,
  staging,
  production,
}

/// Immutable bootstrap configuration supplied by each TekKid game app.
@immutable
class TekKidConfig {
  final String appId;
  final String appVersion;
  final TekKidEnvironment environment;
  final Uri? timeSyncEndpoint;
  final String databaseName;
  final bool enableDebugLogs;
  final int maxLogEntries;
  final bool attachLifecycleObserver;

  const TekKidConfig({
    required this.appId,
    this.appVersion = '1.0.0',
    this.environment = kReleaseMode
        ? TekKidEnvironment.production
        : TekKidEnvironment.development,
    this.timeSyncEndpoint,
    this.databaseName = 'tekkid_sdk.db',
    this.enableDebugLogs = kDebugMode,
    this.maxLogEntries = 500,
    this.attachLifecycleObserver = true,
  });
}

/// Root container and entry point for TekKid SDK core services.
///
/// Games initialize this once during startup via [TekKidSdk.initialize] and
/// register app-specific tasks or sub-modules against its core services.
class TekKidSdk {
  static TekKidSdk? _instance;

  final TekKidConfig config;
  final TekKidLogger logger;
  final AppLifecycleHub lifecycle;
  final KeyValueStore kv;
  final TekKidDatabase database;
  final ServerTimeService time;
  final ConsentCoordinator consent;
  final StartupCoordinator startup;

  StreamSubscription<TekKidLifecycleTransition>? _lifecycleSub;

  TekKidSdk._({
    required this.config,
    required this.logger,
    required this.lifecycle,
    required this.kv,
    required this.database,
    required this.time,
    required this.consent,
    required this.startup,
  });

  /// Whether [TekKidSdk.initialize] has completed.
  static bool get isInitialized => _instance != null;

  /// Active SDK instance. Throws [StateError] if accessed before [initialize].
  static TekKidSdk get instance {
    final current = _instance;
    if (current == null) {
      throw StateError(
        'TekKidSdk has not been initialized. Call TekKidSdk.initialize() first.',
      );
    }
    return current;
  }

  /// Initializes the core TekKid SDK services and runs critical startup tasks.
  static Future<TekKidSdk> initialize({
    required TekKidConfig config,
    KeyValueStore? kvStore,
    TekKidDatabase? database,
    ConsentPort? consentPort,
    http.Client? httpClient,
    List<StartupTask> extraTasks = const [],
  }) async {
    if (_instance != null) {
      return _instance!;
    }

    final logger = TekKidLogger(
      maxEntries: config.maxLogEntries,
      consoleOutput: config.enableDebugLogs,
      minLevel:
          config.enableDebugLogs ? TekKidLogLevel.debug : TekKidLogLevel.info,
    );

    final resolvedKv = kvStore ?? await SharedPreferencesKeyValueStore.open();
    final resolvedDb =
        database ?? createDefaultTekKidDatabase(dbName: config.databaseName);
    final lifecycle = AppLifecycleHub();
    final timeService = ServerTimeService(
      endpoint: config.timeSyncEndpoint,
      httpClient: httpClient,
      kvStore: resolvedKv,
      logger: logger,
    );
    final consent = ConsentCoordinator(
      port: consentPort,
      logger: logger,
    );
    final startup = StartupCoordinator(logger: logger);

    startup.registerTask(
      StartupTask(
        id: 'tekkid_database_open',
        phase: StartupPhase.critical,
        run: resolvedDb.open,
      ),
    );
    startup.registerTask(
      StartupTask(
        id: 'tekkid_consent_gather',
        phase: StartupPhase.background,
        run: () async {
          await consent.ensureConsent();
        },
      ),
    );
    if (config.timeSyncEndpoint != null) {
      startup.registerTask(
        StartupTask(
          id: 'tekkid_server_time_sync',
          phase: StartupPhase.background,
          run: () async {
            await timeService.sync();
          },
        ),
      );
    }
    startup.registerAll(extraTasks);

    final sdk = TekKidSdk._(
      config: config,
      logger: logger,
      lifecycle: lifecycle,
      kv: resolvedKv,
      database: resolvedDb,
      time: timeService,
      consent: consent,
      startup: startup,
    );

    if (config.attachLifecycleObserver) {
      lifecycle.attach();
    }

    sdk._lifecycleSub = lifecycle.transitions.listen((transition) {
      if (transition == TekKidLifecycleTransition.resumed &&
          config.timeSyncEndpoint != null) {
        unawaited(timeService.sync());
      }
    });

    await startup.runCritical();
    _instance = sdk;

    logger.info(
      'TekKidSdk',
      'Initialized appId=${config.appId} env=${config.environment.name} dbPersistent=${resolvedDb.isPersistent}',
    );
    return sdk;
  }

  /// Disposes SDK resources and clears the singleton (for unit tests).
  static Future<void> resetForTesting() async {
    final current = _instance;
    _instance = null;
    if (current == null) return;
    await current._lifecycleSub?.cancel();
    current.time.dispose();
    await current.database.close();
    await current.consent.dispose();
    await current.lifecycle.dispose();
    await current.logger.dispose();
  }
}
