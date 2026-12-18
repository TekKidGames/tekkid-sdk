# TekKid SDK

Modular, clean-room Flutter studio SDK for **TekKidGames** covering app startup, hybrid storage, privacy consent, telemetry/A-B testing, ads gating, economy ledger, remote config/CDN assets, growth popups, and in-app QA diagnostics.

## Packages (`packages/`)

| Package | Purpose | Key Exports |
| :--- | :--- | :--- |
| `tekkid_core` | Phased startup pipeline, app lifecycle/session hub, UTC server-time sync, hybrid storage (`SharedPreferences` + SQLite `sqflite` on Mobile / InMemory on Web), privacy consent coordinator, ring-buffered logger | `TekKidSdk`, `StartupCoordinator`, `AppLifecycleHub`, `ServerTimeService`, `KeyValueStore`, `TekKidDatabase`, `ConsentCoordinator`, `TekKidLogger` |
| `tekkid_analytics` | Multi-sink analytics dispatcher with super properties, Crashlytics global handlers & breadcrumbs, deterministic A/B testing | `AnalyticsHub`, `FirebaseAnalyticsSink`, `DebugAnalyticsSink`, `FirebaseCrashReporter`, `AbTestManager` |
| `tekkid_ads` | Ad provider port (AdMob / Mock; AppLovin MAX planned), mutual-exclusion fullscreen coordinator, FTUE & frequency capping, App Open ads | `AdProviderPort`, `MockAdProvider`, `FullscreenAdCoordinator`, `AdsPolicyConfig` |
| `tekkid_economy` | Persistent SKU balances, atomic reward bundles, audit ledger, IAP order history | `InventoryManager`, `RewardBundle`, `LedgerEntry`, `OrderRecord` |
| `tekkid_remote` | Unified Firebase Remote Config with local QA overrides, primary+fallback CDN downloader, safe ZIP bundle extractor | `RemoteConfigManager`, `AssetCdnManager` |
| `tekkid_growth` | Priority-ordered sequential popup queue with flow locks & suppression, campaign reminder cadence engine, smart Rate-Us eligibility engine | `PopupQueueManager`, `PopupRequest`, `CampaignReminderManager`, `CampaignReminderPolicy`, `SmartRatingManager` |
| `tekkid_qa` | Reusable 4-tab in-app QA inspector (Health, Live Analytics, Logs, Custom Game Actions) | `TekKidQaPanel`, `TekKidQaAction` |

## Installation in a Game App

Resolve the 40-char commit SHA of the target release tag first:

```bash
git ls-remote --tags https://github.com/TekKidGames/tekkid-sdk.git v0.1.0^{}
```

> **Why commit-SHA pinning?** Inside `tekkid-sdk`, sibling packages reference each other with relative `path: ../tekkid_*` dependencies for clean monorepo testing. When Dart `pub` resolves a `git:` dependency, it converts those internal relative paths to the resolved 40-char commit SHA. Pinning the exact commit SHA of the release tag ensures every direct and transitive reference matches identically.

Add the packages you need via Git dependencies pinned to that SHA (e.g. `v0.2.0` = `87490a85481d1b3f625475069c2a8a6eb8360e9c`):

```yaml
dependencies:
  tekkid_core:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_core
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_analytics:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_analytics
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_ads:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_ads
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_economy:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_economy
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_remote:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_remote
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_growth:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_growth
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
  tekkid_qa:
    git:
      url: https://github.com/TekKidGames/tekkid-sdk.git
      path: packages/tekkid_qa
      ref: 87490a85481d1b3f625475069c2a8a6eb8360e9c # v0.2.0
```

### Quick Bootstrap

```dart
final sdk = await TekKidSdk.initialize(
  config: TekKidConfig(
    appId: 'my_game',
    timeSyncEndpoint: Uri.parse('https://cdn.example.com/catalog.json'),
  ),
  consentPort: myUmpConsentPort,
  extraTasks: [
    StartupTask(
      id: 'load_assets',
      phase: StartupPhase.firstPlayable,
      run: GameAssets.loadAll,
    ),
  ],
);

// During splash / loading screen:
await sdk.startup.runFirstPlayable();
unawaited(sdk.startup.runBackground());
```

## Local Development Against a Game App

To iterate on SDK packages locally alongside a game repo without pushing tags on every edit, create an untracked `pubspec_overrides.yaml` in the game repo root:

```yaml
dependency_overrides:
  tekkid_core:
    path: ../tekkid-sdk/packages/tekkid_core
  tekkid_analytics:
    path: ../tekkid-sdk/packages/tekkid_analytics
  tekkid_ads:
    path: ../tekkid-sdk/packages/tekkid_ads
  tekkid_economy:
    path: ../tekkid-sdk/packages/tekkid_economy
  tekkid_remote:
    path: ../tekkid-sdk/packages/tekkid_remote
  tekkid_growth:
    path: ../tekkid-sdk/packages/tekkid_growth
  tekkid_qa:
    path: ../tekkid-sdk/packages/tekkid_qa
```

## Running Tests & Static Analysis

```bash
for pkg in packages/tekkid_core packages/tekkid_analytics packages/tekkid_ads packages/tekkid_economy packages/tekkid_remote packages/tekkid_growth packages/tekkid_qa; do
  (cd "$pkg" && flutter pub get && flutter analyze && flutter test)
done
```

## Release Tagging Convention

SDK releases follow semantic versioning (`vX.Y.Z`):

1. Ensure all 7 packages pass `flutter analyze` and `flutter test` on `main`.
2. Bump `version:` in modified `packages/*/pubspec.yaml` files as needed.
3. Create and push an annotated tag:
   ```bash
   git tag -a v0.2.0 -m "TekKid SDK v0.2.0"
   git push origin v0.2.0
   ```
4. Resolve the tag's commit SHA (`git rev-parse v0.2.0^{}`) and update `ref:` in consumer game `pubspec.yaml` files before running `flutter pub upgrade`.
