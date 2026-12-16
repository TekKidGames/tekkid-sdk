import 'dart:convert';
import 'package:meta/meta.dart';
import 'package:tekkid_core/tekkid_core.dart';

/// Cadence rules governing recurring live-ops campaign reminder popups
/// (e.g. seasonal events, time-limited challenges, or promo announcements).
@immutable
class CampaignReminderPolicy {
  /// Maximum number of times the reminder popup may be shown for a single campaign.
  final int maxShowsPerCampaign;

  /// When `true`, shows at most once per local calendar day (`YYYY-MM-DD`).
  final bool maxOncePerDay;

  /// When `true`, manually opening the campaign destination today suppresses the
  /// reminder popup for the remainder of that local calendar day without
  /// consuming [maxShowsPerCampaign].
  final bool suppressIfEnteredToday;

  /// Optional minimum elapsed duration between consecutive shows.
  final Duration minCooldown;

  const CampaignReminderPolicy({
    this.maxShowsPerCampaign = 3,
    this.maxOncePerDay = true,
    this.suppressIfEnteredToday = true,
    this.minCooldown = Duration.zero,
  });
}

/// Persisted reminder telemetry for a single campaign ID.
@immutable
class CampaignReminderRecord {
  final int shownCount;
  final String? lastShownDay;
  final int? lastShownAtMs;
  final String? lastEnteredDay;

  const CampaignReminderRecord({
    this.shownCount = 0,
    this.lastShownDay,
    this.lastShownAtMs,
    this.lastEnteredDay,
  });

  factory CampaignReminderRecord.fromJson(Map<String, dynamic> json) {
    return CampaignReminderRecord(
      shownCount: (json['shown_count'] as num?)?.toInt() ?? 0,
      lastShownDay: json['last_shown_day'] as String?,
      lastShownAtMs: (json['last_shown_at_ms'] as num?)?.toInt(),
      lastEnteredDay: json['last_entered_day'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'shown_count': shownCount,
      if (lastShownDay != null) 'last_shown_day': lastShownDay,
      if (lastShownAtMs != null) 'last_shown_at_ms': lastShownAtMs,
      if (lastEnteredDay != null) 'last_entered_day': lastEnteredDay,
    };
  }

  CampaignReminderRecord copyWith({
    int? shownCount,
    String? lastShownDay,
    int? lastShownAtMs,
    String? lastEnteredDay,
  }) {
    return CampaignReminderRecord(
      shownCount: shownCount ?? this.shownCount,
      lastShownDay: lastShownDay ?? this.lastShownDay,
      lastShownAtMs: lastShownAtMs ?? this.lastShownAtMs,
      lastEnteredDay: lastEnteredDay ?? this.lastEnteredDay,
    );
  }
}

/// Manages campaign reminder eligibility, daily frequency caps, campaign-total
/// caps, and manual-visit suppression across restarts via [KeyValueStore].
class CampaignReminderManager {
  final KeyValueStore _kv;
  final CampaignReminderPolicy policy;
  final DateTime Function() _now;
  final String _namespace;
  final String _storageKey;

  Map<String, CampaignReminderRecord>? _cache;

  CampaignReminderManager({
    required KeyValueStore kvStore,
    this.policy = const CampaignReminderPolicy(),
    DateTime Function()? nowProvider,
    String namespace = 'growth_campaigns',
    String storageKey = 'campaign_reminders_v1',
  })  : _kv = kvStore,
        _now = nowProvider ?? DateTime.now,
        _namespace = namespace,
        _storageKey = storageKey;

  /// Returns the current local calendar date formatted as `YYYY-MM-DD`.
  String todayLocalKey() {
    final local = _now().toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, CampaignReminderRecord> _ensureLoaded() {
    final cached = _cache;
    if (cached != null) return cached;

    final loaded = <String, CampaignReminderRecord>{};
    final raw = _kv.getString(_storageKey, namespace: _namespace);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            final value = entry.value;
            if (value is Map) {
              loaded[entry.key] = CampaignReminderRecord.fromJson(
                Map<String, dynamic>.from(value),
              );
            }
          }
        }
      } catch (_) {
        // Ignore corrupted JSON and recover cleanly with empty map.
      }
    }
    _cache = loaded;
    return loaded;
  }

  Future<void> _persist(Map<String, CampaignReminderRecord> map) async {
    final encoded = jsonEncode(
      <String, dynamic>{
        for (final entry in map.entries) entry.key: entry.value.toJson(),
      },
    );
    await _kv.setString(_storageKey, encoded, namespace: _namespace);
  }

  CampaignReminderRecord recordFor(String campaignId) {
    if (campaignId.isEmpty) return const CampaignReminderRecord();
    return _ensureLoaded()[campaignId] ?? const CampaignReminderRecord();
  }

  int shownCount(String campaignId) => recordFor(campaignId).shownCount;

  bool hasShown(String campaignId) => shownCount(campaignId) > 0;

  bool hasShownToday(String campaignId) =>
      campaignId.isNotEmpty &&
      recordFor(campaignId).lastShownDay == todayLocalKey();

  bool hasEnteredToday(String campaignId) =>
      campaignId.isNotEmpty &&
      recordFor(campaignId).lastEnteredDay == todayLocalKey();

  /// Returns whether a reminder popup for [campaignId] may auto-show now.
  bool shouldShow(
    String campaignId, {
    bool isActive = true,
    bool isCompleted = false,
  }) {
    if (campaignId.isEmpty ||
        !isActive ||
        isCompleted ||
        policy.maxShowsPerCampaign <= 0) {
      return false;
    }

    final record = recordFor(campaignId);
    if (record.shownCount >= policy.maxShowsPerCampaign) {
      return false;
    }

    final today = todayLocalKey();
    if (policy.maxOncePerDay && record.lastShownDay == today) {
      return false;
    }
    if (policy.suppressIfEnteredToday && record.lastEnteredDay == today) {
      return false;
    }

    if (policy.minCooldown > Duration.zero && record.lastShownAtMs != null) {
      final elapsed = _now().toUtc().difference(
            DateTime.fromMillisecondsSinceEpoch(
              record.lastShownAtMs!,
              isUtc: true,
            ),
          );
      if (elapsed < policy.minCooldown) {
        return false;
      }
    }

    return true;
  }

  /// Records that a reminder popup was presented for [campaignId].
  Future<void> markShown(String campaignId) async {
    if (campaignId.isEmpty) return;
    final map = _ensureLoaded();
    final current = map[campaignId] ?? const CampaignReminderRecord();
    map[campaignId] = current.copyWith(
      shownCount: current.shownCount + 1,
      lastShownDay: todayLocalKey(),
      lastShownAtMs: _now().toUtc().millisecondsSinceEpoch,
    );
    await _persist(map);
  }

  /// Records that the user entered the campaign destination manually today.
  Future<void> markEntered(String campaignId) async {
    if (campaignId.isEmpty) return;
    final map = _ensureLoaded();
    final current = map[campaignId] ?? const CampaignReminderRecord();
    final today = todayLocalKey();
    if (current.lastEnteredDay == today) return;
    map[campaignId] = current.copyWith(lastEnteredDay: today);
    await _persist(map);
  }

  /// Imports legacy shown campaign IDs as `shownCount: 1` without overwriting
  /// campaigns that already have richer reminder history.
  Future<void> migrateLegacyShownIds(Iterable<String> campaignIds) async {
    final map = _ensureLoaded();
    var changed = false;
    for (final id in campaignIds) {
      if (id.isEmpty || map.containsKey(id)) continue;
      map[id] = const CampaignReminderRecord(shownCount: 1);
      changed = true;
    }
    if (changed) {
      await _persist(map);
    }
  }

  /// Exposes a snapshot copy of all stored reminder records (e.g. for migration).
  Map<String, CampaignReminderRecord> snapshotAll() {
    return Map<String, CampaignReminderRecord>.unmodifiable(_ensureLoaded());
  }

  Future<void> resetCampaign(String campaignId) async {
    if (campaignId.isEmpty) return;
    final map = _ensureLoaded();
    if (map.remove(campaignId) != null) {
      await _persist(map);
    }
  }

  Future<void> resetAll() async {
    _cache = <String, CampaignReminderRecord>{};
    await _kv.remove(_storageKey, namespace: _namespace);
  }
}
