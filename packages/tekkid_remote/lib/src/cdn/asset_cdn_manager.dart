import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:tekkid_core/tekkid_core.dart';

/// Result of downloading and extracting a versioned remote ZIP bundle.
class ExtractedAssetBundle {
  final String bundleId;
  final int version;
  final Uri resolvedUri;
  final Map<String, Uint8List> files;

  const ExtractedAssetBundle({
    required this.bundleId,
    required this.version,
    required this.resolvedUri,
    required this.files,
  });
}

/// Downloads JSON/ZIP assets from a primary CDN (e.g. Cloudflare R2) with
/// automatic fallback to a secondary origin, in-memory cache, and safe ZIP
/// extraction (works on both Mobile and Web).
class AssetCdnManager {
  final Uri primaryBaseUri;
  final Uri? fallbackBaseUri;
  final http.Client _httpClient;
  final bool _ownsClient;
  final TekKidLogger? _logger;
  final Duration timeout;
  final Map<String, ExtractedAssetBundle> _bundleCache = {};

  AssetCdnManager({
    required this.primaryBaseUri,
    this.fallbackBaseUri,
    http.Client? httpClient,
    TekKidLogger? logger,
    this.timeout = const Duration(seconds: 12),
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _logger = logger;

  /// Resolves a relative asset path against [primaryBaseUri] and optional [fallbackBaseUri].
  List<Uri> resolveCandidates(String relativeOrAbsolutePath) {
    final parsed = Uri.tryParse(relativeOrAbsolutePath);
    if (parsed != null && parsed.hasScheme) {
      return [parsed];
    }
    final clean = relativeOrAbsolutePath.startsWith('/')
        ? relativeOrAbsolutePath.substring(1)
        : relativeOrAbsolutePath;
    return [
      primaryBaseUri.resolve(clean),
      if (fallbackBaseUri != null) fallbackBaseUri!.resolve(clean),
    ];
  }

  /// Fetches raw bytes trying primary CDN first, then fallback origin if configured.
  Future<(Uint8List bytes, Uri resolvedUri)?> fetchBytes(
    String relativeOrAbsolutePath,
  ) async {
    for (final uri in resolveCandidates(relativeOrAbsolutePath)) {
      try {
        final resp = await _httpClient.get(uri).timeout(timeout);
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return (resp.bodyBytes, uri);
        }
        _logger?.warning(
          'AssetCdn',
          'HTTP ${resp.statusCode} for $uri; trying next candidate',
        );
      } catch (e, st) {
        _logger?.warning(
          'AssetCdn',
          'Fetch error for $uri',
          error: e,
          stackTrace: st,
        );
      }
    }
    return null;
  }

  /// Downloads and extracts a ZIP archive into an in-memory map keyed by file
  /// path, caching by `(bundleId, version)`.
  Future<ExtractedAssetBundle?> fetchZipBundle({
    required String bundleId,
    required int version,
    required String zipPath,
  }) async {
    final cacheKey = '$bundleId@$version';
    final cached = _bundleCache[cacheKey];
    if (cached != null) return cached;

    final fetched = await fetchBytes(zipPath);
    if (fetched == null) return null;

    final (bytes, uri) = fetched;
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, Uint8List>{};
    for (final file in archive) {
      if (!file.isFile) continue;
      // Guard against zip-slip path traversal.
      final name = file.name.replaceAll('\\', '/');
      if (name.contains('..')) continue;
      files[name] = Uint8List.fromList(file.content as List<int>);
    }

    final bundle = ExtractedAssetBundle(
      bundleId: bundleId,
      version: version,
      resolvedUri: uri,
      files: files,
    );
    _bundleCache[cacheKey] = bundle;
    return bundle;
  }

  void clearCache() {
    _bundleCache.clear();
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
