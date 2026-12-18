import 'dart:async';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:tekkid_core/tekkid_core.dart';

import '../hub/analytics_hub.dart';
import '../models/analytics_event.dart';

/// Definition of a client-side A/B experiment with optional traffic weights.
@immutable
class AbExperiment {
  final String id;
  final List<String> variants;
  final List<int>? weights;
  final String defaultVariant;

  const AbExperiment({
    required this.id,
    required this.variants,
    required this.defaultVariant,
    this.weights,
  });
}

/// Deterministic A/B experiment assignment and exposure tracker.
///
/// Assignments are sticky per device (`install_id` persisted in [KeyValueStore]),
/// support Remote Config or QA overrides, and emit a single
/// [TekKidStandardEvents.experimentExposure] per session when read.
class AbTestManager {
  static const _namespace = 'abtest';
  static const _installIdKey = 'install_id';
  static const _overridePrefix = 'override_';
  static const _assignedPrefix = 'assigned_';

  final KeyValueStore _kv;
  final AnalyticsHub? _analytics;
  final TekKidLogger? _logger;
  final Map<String, AbExperiment> _experiments = <String, AbExperiment>{};
  final Set<String> _exposedThisSession = <String>{};

  late final String _installId;

  AbTestManager({
    required KeyValueStore kvStore,
    AnalyticsHub? analytics,
    TekKidLogger? logger,
    String? installIdOverride,
  }) : _kv = kvStore,
       _analytics = analytics,
       _logger = logger {
    _installId = installIdOverride ?? _loadOrCreateInstallId();
  }

  String get installId => _installId;

  String _loadOrCreateInstallId() {
    final existing = _kv.getString(_installIdKey, namespace: _namespace);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final rng = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final generated = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    unawaited(_kv.setString(_installIdKey, generated, namespace: _namespace));
    return generated;
  }

  void registerExperiment(AbExperiment experiment) {
    _experiments[experiment.id] = experiment;
  }

  void registerAll(Iterable<AbExperiment> experiments) {
    for (final exp in experiments) {
      registerExperiment(exp);
    }
  }

  /// Sets or clears a forced variant override (from Remote Config or QA Panel).
  Future<void> setOverride(String experimentId, String? variant) async {
    final key = '$_overridePrefix$experimentId';
    if (variant == null || variant.isEmpty) {
      await _kv.remove(key, namespace: _namespace);
    } else {
      await _kv.setString(key, variant, namespace: _namespace);
    }
    _exposedThisSession.remove(experimentId);
  }

  /// Resolves the active variant for [experimentId] and optionally logs exposure.
  String getVariant(String experimentId, {bool recordExposure = true}) {
    final experiment = _experiments[experimentId];
    final override = _kv.getString(
      '$_overridePrefix$experimentId',
      namespace: _namespace,
    );
    String variant;
    String source;

    if (override != null && override.isNotEmpty) {
      variant = override;
      source = 'override';
    } else if (experiment == null || experiment.variants.isEmpty) {
      return experiment?.defaultVariant ?? 'control';
    } else {
      final persisted = _kv.getString(
        '$_assignedPrefix$experimentId',
        namespace: _namespace,
      );
      if (persisted != null && experiment.variants.contains(persisted)) {
        variant = persisted;
        source = 'persisted';
      } else {
        variant = _assignDeterministically(experiment);
        source = 'hash';
        unawaited(
          _kv.setString(
            '$_assignedPrefix$experimentId',
            variant,
            namespace: _namespace,
          ),
        );
      }
    }

    if (recordExposure && _exposedThisSession.add(experimentId)) {
      _analytics?.setSuperProperty('ab_$experimentId', variant);
      unawaited(
        _analytics?.logEvent(
          TekKidStandardEvents.experimentExposure,
          parameters: {
            'experiment_id': experimentId,
            'variant': variant,
            'source': source,
          },
        ),
      );
      _logger?.info(
        'AbTest',
        'Exposed experiment=$experimentId variant=$variant source=$source',
      );
    }

    return variant;
  }

  /// Snapshot of all registered experiments and their resolved variants
  /// without firing exposure events (for QA inspection).
  Map<String, String> snapshotAssignments() {
    return {
      for (final id in _experiments.keys)
        id: getVariant(id, recordExposure: false),
    };
  }

  String _assignDeterministically(AbExperiment experiment) {
    final variants = experiment.variants;
    final weights = experiment.weights;
    final hash = _fnv1a32('$_installId:${experiment.id}');

    if (weights != null && weights.length == variants.length) {
      final totalWeight = weights.fold<int>(
        0,
        (sum, w) => sum + (w > 0 ? w : 0),
      );
      if (totalWeight > 0) {
        final bucket = hash % totalWeight;
        var cursor = 0;
        for (var i = 0; i < variants.length; i++) {
          cursor += weights[i] > 0 ? weights[i] : 0;
          if (bucket < cursor) {
            return variants[i];
          }
        }
      }
    }

    return variants[hash % variants.length];
  }

  static int _fnv1a32(String input) {
    var hash = 0x811c9dc5;
    for (final codeUnit in input.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}
