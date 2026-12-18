import 'package:material_ui/material_ui.dart';
import 'package:tekkid_analytics/tekkid_analytics.dart';
import 'package:tekkid_core/tekkid_core.dart';
import 'package:tekkid_remote/tekkid_remote.dart';

/// Custom QA action button registered by a specific game app.
class TekKidQaAction {
  final String label;
  final String? subtitle;
  final Future<void> Function() onTap;

  const TekKidQaAction({
    required this.label,
    required this.onTap,
    this.subtitle,
  });
}

/// Reusable multi-tab in-app QA inspector for TekKid SDK.
///
/// Displays SDK health/diagnostics, live analytics feed, ring-buffered logs,
/// and game-specific test hooks.
class TekKidQaPanel extends StatelessWidget {
  final TekKidSdk sdk;
  final DebugAnalyticsSink? analyticsSink;
  final AbTestManager? abTest;
  final RemoteConfigManager? remoteConfig;
  final List<TekKidQaAction> customActions;

  const TekKidQaPanel({
    super.key,
    required this.sdk,
    this.analyticsSink,
    this.abTest,
    this.remoteConfig,
    this.customActions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('TekKid QA • ${sdk.config.appId}'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Health'),
              Tab(text: 'Analytics'),
              Tab(text: 'Logs'),
              Tab(text: 'Actions'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _HealthTab(sdk: sdk, abTest: abTest, remoteConfig: remoteConfig),
            _AnalyticsTab(sink: analyticsSink),
            _LogsTab(logger: sdk.logger),
            _ActionsTab(actions: customActions),
          ],
        ),
      ),
    );
  }
}

class _HealthTab extends StatelessWidget {
  final TekKidSdk sdk;
  final AbTestManager? abTest;
  final RemoteConfigManager? remoteConfig;

  const _HealthTab({required this.sdk, this.abTest, this.remoteConfig});

  @override
  Widget build(BuildContext context) {
    final report = sdk.startup.report;
    final rows = <(String, String)>[
      ('App ID', sdk.config.appId),
      ('Environment', sdk.config.environment.name),
      ('DB Persistent (SQLite)', '${sdk.database.isPersistent}'),
      ('Consent Status', sdk.consent.current.status.name),
      ('Can Request Ads', '${sdk.consent.canRequestAds}'),
      ('Can Collect Analytics', '${sdk.consent.canCollectAnalytics}'),
      ('Server Time Synced', '${sdk.time.hasSynced}'),
      ('Clock Offset', '${sdk.time.clockOffset.inMilliseconds} ms'),
      ('Clock Skewed', '${sdk.time.isClockSkewed}'),
      ('Critical Startup', '${report.criticalDuration.inMilliseconds} ms'),
      ('Sessions', '${sdk.lifecycle.sessionCount}'),
      if (abTest != null)
        ('A/B Assignments', '${abTest!.snapshotAssignments()}'),
      if (remoteConfig != null)
        ('RC Local Overrides', '${remoteConfig!.localOverrides.length}'),
    ];

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final (label, value) = rows[index];
        return ListTile(
          dense: true,
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          trailing: Text(value),
        );
      },
    );
  }
}

class _AnalyticsTab extends StatelessWidget {
  final DebugAnalyticsSink? sink;

  const _AnalyticsTab({this.sink});

  @override
  Widget build(BuildContext context) {
    final activeSink = sink;
    if (activeSink == null) {
      return const Center(child: Text('No DebugAnalyticsSink attached.'));
    }
    final events = activeSink.events.reversed.toList(growable: false);
    if (events.isEmpty) {
      return const Center(child: Text('No analytics events logged yet.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: events.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final ev = events[i];
        return ListTile(
          dense: true,
          title: Text(
            ev.name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text('${ev.parameters}'),
        );
      },
    );
  }
}

class _LogsTab extends StatelessWidget {
  final TekKidLogger logger;

  const _LogsTab({required this.logger});

  @override
  Widget build(BuildContext context) {
    final entries = logger.entries.reversed.toList(growable: false);
    if (entries.isEmpty) {
      return const Center(child: Text('No SDK logs yet.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: entries.length,
      itemBuilder: (_, i) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            entries[i].formatLine(),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
        );
      },
    );
  }
}

class _ActionsTab extends StatelessWidget {
  final List<TekKidQaAction> actions;

  const _ActionsTab({required this.actions});

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) {
      return const Center(child: Text('No custom game QA actions registered.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: actions.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final action = actions[i];
        return ListTile(
          title: Text(action.label),
          subtitle: action.subtitle != null ? Text(action.subtitle!) : null,
          trailing: const Icon(Icons.play_arrow),
          onTap: () => action.onTap(),
        );
      },
    );
  }
}
