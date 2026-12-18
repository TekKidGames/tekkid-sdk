import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tekkid_core/tekkid_core.dart';
import 'package:tekkid_remote/tekkid_remote.dart';

void main() {
  group('RemoteConfigManager', () {
    test('resolves local override > remote backend > defaults', () async {
      final kv = InMemoryKeyValueStore();
      final backend = InMemoryRemoteConfigBackend({
        'event_enabled': true,
        'ads_json': '{"deals": 3}',
      });
      final rc = RemoteConfigManager(
        backend: backend,
        kvStore: kv,
        defaults: {'event_enabled': false, 'only_default': 7},
      );

      expect(rc.getBool('event_enabled'), isTrue);
      expect(rc.getInt('only_default'), 7);
      expect(rc.getJsonMap('ads_json'), {'deals': 3});

      await rc.setLocalOverride('event_enabled', 'false');
      expect(rc.getBool('event_enabled'), isFalse);

      await rc.clearLocalOverrides();
      expect(rc.getBool('event_enabled'), isTrue);
    });
  });

  group('AssetCdnManager', () {
    test('falls back to secondary origin and extracts ZIP safely', () async {
      final archive = Archive()
        ..addFile(ArchiveFile('meta.json', 11, utf8.encode('{"ok":true}')))
        ..addFile(ArchiveFile('../evil.txt', 4, utf8.encode('nope')));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final client = MockClient((request) async {
        if (request.url.host == 'primary.example.com') {
          return http.Response('fail', 503);
        }
        return http.Response.bytes(zipBytes, 200);
      });

      final cdn = AssetCdnManager(
        primaryBaseUri: Uri.parse('https://primary.example.com/assets/'),
        fallbackBaseUri: Uri.parse('https://fallback.example.com/assets/'),
        httpClient: client,
      );

      final bundle = await cdn.fetchZipBundle(
        bundleId: 'winter_2026',
        version: 1,
        zipPath: 'events/winter.zip',
      );
      expect(bundle, isNotNull);
      expect(bundle!.resolvedUri.host, 'fallback.example.com');
      expect(bundle.files.keys, ['meta.json']);
      expect(utf8.decode(bundle.files['meta.json']!), '{"ok":true}');
    });
  });
}
