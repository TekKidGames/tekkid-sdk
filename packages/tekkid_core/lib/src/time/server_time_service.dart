import 'dart:convert';

import 'package:http/http.dart' as http;

import '../logging/tek_kid_logger.dart';
import '../storage/key_value_store.dart';

/// Synchronizes trusted UTC server time to prevent device-clock manipulation
/// in Daily Challenges, seasonal LiveOps events, and weekly leaderboards.
///
/// Works with either a lightweight JSON time endpoint (`{"timestamp": ...}` /
/// `{"utc": ...}`) or any HTTPS endpoint (such as Cloudflare R2) via its
/// standard HTTP `Date` response header.
class ServerTimeService {
  static const _kvNamespace = 'time';
  static const _offsetKey = 'clock_offset_ms';
  static const _lastSyncedKey = 'last_synced_at_ms';

  static const _months = <String, int>{
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };

  final Uri? endpoint;
  final http.Client _httpClient;
  final bool _ownsClient;
  final KeyValueStore? _kv;
  final TekKidLogger? _logger;
  final DateTime Function() _deviceNowUtc;
  final Duration skewThreshold;
  final Duration requestTimeout;

  Duration _clockOffset = Duration.zero;
  DateTime? _lastSyncedAtUtc;
  bool _hasSyncedThisRun = false;

  ServerTimeService({
    this.endpoint,
    http.Client? httpClient,
    KeyValueStore? kvStore,
    TekKidLogger? logger,
    DateTime Function()? deviceNowUtc,
    this.skewThreshold = const Duration(minutes: 2),
    this.requestTimeout = const Duration(seconds: 5),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _kv = kvStore,
       _logger = logger,
       _deviceNowUtc = deviceNowUtc ?? (() => DateTime.now().toUtc()) {
    _restorePersistedOffset();
  }

  /// Current `serverUtc - deviceUtc` offset.
  Duration get clockOffset => _clockOffset;

  /// True if the device clock differs from server time by more than [skewThreshold].
  bool get isClockSkewed => _clockOffset.abs() >= skewThreshold;

  /// True once at least one sync succeeded in the current app run.
  bool get hasSynced => _hasSyncedThisRun;

  /// Timestamp of the last successful sync (in UTC), if any.
  DateTime? get lastSyncedAtUtc => _lastSyncedAtUtc;

  /// Trusted UTC time adjusted by [clockOffset].
  DateTime nowUtc() => _deviceNowUtc().add(_clockOffset);

  /// Trusted local time adjusted by [clockOffset].
  DateTime nowLocal() => nowUtc().toLocal();

  void _restorePersistedOffset() {
    final kv = _kv;
    if (kv == null) return;
    final savedOffsetMs = kv.getInt(_offsetKey, namespace: _kvNamespace);
    if (savedOffsetMs != null) {
      _clockOffset = Duration(milliseconds: savedOffsetMs);
    }
    final savedSyncedMs = kv.getInt(_lastSyncedKey, namespace: _kvNamespace);
    if (savedSyncedMs != null) {
      _lastSyncedAtUtc = DateTime.fromMillisecondsSinceEpoch(
        savedSyncedMs,
        isUtc: true,
      );
    }
  }

  /// Fetches server time and updates [clockOffset]. Returns `true` on success.
  Future<bool> sync({Uri? overrideEndpoint}) async {
    final target = overrideEndpoint ?? endpoint;
    if (target == null) return false;

    final startedAt = _deviceNowUtc();
    try {
      http.Response response;
      try {
        response = await _httpClient.head(target).timeout(requestTimeout);
        if (response.statusCode == 405 || response.headers['date'] == null) {
          response = await _httpClient.get(target).timeout(requestTimeout);
        }
      } catch (_) {
        response = await _httpClient.get(target).timeout(requestTimeout);
      }

      if (response.statusCode < 200 || response.statusCode >= 400) {
        _logger?.warning(
          'ServerTime',
          'Sync returned HTTP ${response.statusCode} from $target',
        );
        return false;
      }

      final finishedAt = _deviceNowUtc();
      final rttHalfMs = finishedAt.difference(startedAt).inMilliseconds ~/ 2;
      final serverUtc = _extractServerTimeUtc(response);
      if (serverUtc == null) {
        _logger?.warning(
          'ServerTime',
          'No parseable timestamp or Date header from $target',
        );
        return false;
      }

      final estimatedServerNow = serverUtc.add(
        Duration(milliseconds: rttHalfMs),
      );
      _clockOffset = estimatedServerNow.difference(finishedAt);
      _lastSyncedAtUtc = estimatedServerNow;
      _hasSyncedThisRun = true;

      await _kv?.setInt(
        _offsetKey,
        _clockOffset.inMilliseconds,
        namespace: _kvNamespace,
      );
      await _kv?.setInt(
        _lastSyncedKey,
        estimatedServerNow.millisecondsSinceEpoch,
        namespace: _kvNamespace,
      );

      _logger?.info(
        'ServerTime',
        'Synced offset=${_clockOffset.inMilliseconds}ms skewed=$isClockSkewed',
      );
      return true;
    } catch (e, st) {
      _logger?.warning(
        'ServerTime',
        'Failed to sync server time from $target',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  DateTime? _extractServerTimeUtc(http.Response response) {
    final body = response.body.trim();
    if (body.isNotEmpty && body.startsWith('{')) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          final ts = _parseJsonTimestamp(decoded);
          if (ts != null) return ts;
        }
      } catch (_) {
        // Fall through to HTTP Date header parsing.
      }
    }

    final dateHeader = response.headers['date'] ?? response.headers['Date'];
    if (dateHeader != null && dateHeader.isNotEmpty) {
      return parseHttpDate(dateHeader);
    }
    return null;
  }

  DateTime? _parseJsonTimestamp(Map<String, dynamic> map) {
    final raw =
        map['timestamp'] ??
        map['server_time'] ??
        map['time'] ??
        map['utc'] ??
        (map['data'] is Map ? (map['data'] as Map)['timestamp'] : null);
    if (raw is int) {
      // Distinguish seconds vs milliseconds epoch.
      final ms = raw < 100000000000 ? raw * 1000 : raw;
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }
    if (raw is String) {
      return DateTime.tryParse(raw)?.toUtc();
    }
    return null;
  }

  /// Parses RFC 7231 IMF-fixdate strings like `Tue, 15 Dec 2026 15:30:00 GMT`.
  static DateTime? parseHttpDate(String raw) {
    final match = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    final day = int.tryParse(match.group(1)!);
    final month = _months[match.group(2)!];
    final year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = int.tryParse(match.group(6)!);
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }
    return DateTime.utc(year, month, day, hour, minute, second);
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
