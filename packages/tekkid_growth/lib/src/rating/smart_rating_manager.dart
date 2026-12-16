import 'package:meta/meta.dart';
import 'package:tekkid_core/tekkid_core.dart';

/// Rules controlling when the player is eligible for a Rate-Us prompt.
@immutable
class SmartRatingPolicy {
  final int minWins;
  final int minStreak;
  final Duration cooldownBetweenPrompts;
  final int maxPromptsLifetime;

  const SmartRatingPolicy({
    this.minWins = 3,
    this.minStreak = 2,
    this.cooldownBetweenPrompts = const Duration(days: 14),
    this.maxPromptsLifetime = 3,
  });
}

/// Tracks rating prompt history and decides when to prompt satisfied players.
class SmartRatingManager {
  static const _ns = 'rating';
  static const _ratedKey = 'has_rated';
  static const _promptCountKey = 'prompt_count';
  static const _lastPromptMsKey = 'last_prompt_ms';

  final KeyValueStore _kv;
  final SmartRatingPolicy policy;
  final DateTime Function() _now;

  SmartRatingManager({
    required KeyValueStore kvStore,
    this.policy = const SmartRatingPolicy(),
    DateTime Function()? nowProvider,
  })  : _kv = kvStore,
        _now = nowProvider ?? DateTime.now;

  bool get hasRated => _kv.getBool(_ratedKey, namespace: _ns) ?? false;
  int get promptCount => _kv.getInt(_promptCountKey, namespace: _ns) ?? 0;

  bool shouldPrompt({
    required int totalWins,
    required int currentStreak,
  }) {
    if (hasRated) return false;
    if (promptCount >= policy.maxPromptsLifetime) return false;
    if (totalWins < policy.minWins) return false;
    if (currentStreak < policy.minStreak) return false;

    final lastMs = _kv.getInt(_lastPromptMsKey, namespace: _ns);
    if (lastMs != null) {
      final elapsed =
          _now().difference(DateTime.fromMillisecondsSinceEpoch(lastMs));
      if (elapsed < policy.cooldownBetweenPrompts) {
        return false;
      }
    }
    return true;
  }

  Future<void> markPromptShown() async {
    await _kv.setInt(_promptCountKey, promptCount + 1, namespace: _ns);
    await _kv.setInt(
      _lastPromptMsKey,
      _now().millisecondsSinceEpoch,
      namespace: _ns,
    );
  }

  Future<void> markRated() async {
    await _kv.setBool(_ratedKey, true, namespace: _ns);
  }
}
