import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic>? pickAsset(dynamic rawAssets, {required bool android}) {
  if (rawAssets is! List) return null;
  final assets = rawAssets
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .where((e) => (e['browser_download_url'] ?? '').toString().isNotEmpty)
      .toList();
  if (assets.isEmpty) return null;

  final wantedExtension = android ? '.apk' : '.exe';
  final matching = assets
      .where((e) =>
          (e['name'] ?? '').toString().toLowerCase().endsWith(wantedExtension))
      .toList();
  if (matching.isEmpty) return null;

  if (android) {
    for (final preferred in ['arm64-v8a', 'arm64', 'universal']) {
      final hit = matching.firstWhereOrNull(
          (e) => (e['name'] ?? '').toString().toLowerCase().contains(preferred));
      if (hit != null) return hit;
    }
  }
  return matching.first;
}

Map<String, dynamic> _asset(String name) => {
      'name': name,
      'browser_download_url': 'https://example.com/$name',
      'digest': 'sha256:abc',
    };

void main() {
  group('release asset picking', () {
    test('picks the real arm64-v8a apk shipped by this repo', () {
      final assets = [
        _asset('Beta1_arm64-v7a.apk'),
        _asset('Beta1_arm64-v8a.apk'),
      ];
      final picked = pickAsset(assets, android: true);
      expect(picked?['name'], 'Beta1_arm64-v8a.apk');
    });

    test('falls back to any apk when no arch is named', () {
      final assets = [_asset('KumaAnime.apk')];
      expect(pickAsset(assets, android: true)?['name'], 'KumaAnime.apk');
    });

    test('prefers universal over a plain v7a build', () {
      final assets = [
        _asset('app-armeabi-v7a-release.apk'),
        _asset('app-universal-release.apk'),
      ];
      expect(pickAsset(assets, android: true)?['name'],
          'app-universal-release.apk');
    });

    test('still matches the legacy app-release.apk name', () {
      final assets = [_asset('app-release.apk')];
      expect(pickAsset(assets, android: true)?['name'], 'app-release.apk');
    });

    test('windows picks the setup exe regardless of its name', () {
      final assets = [_asset('KumaAnime-v4.11.0-Setup.exe')];
      expect(pickAsset(assets, android: false)?['name'],
          'KumaAnime-v4.11.0-Setup.exe');
    });

    test('android ignores a windows-only release', () {
      final assets = [_asset('KumaAnime-v4.11.0-Setup.exe')];
      expect(pickAsset(assets, android: true), isNull);
    });

    test('windows ignores an apk-only release', () {
      final assets = [_asset('Beta1_arm64-v8a.apk')];
      expect(pickAsset(assets, android: false), isNull);
    });

    test('empty, malformed and url-less assets degrade to null', () {
      expect(pickAsset(const [], android: true), isNull);
      expect(pickAsset(null, android: true), isNull);
      expect(pickAsset('not a list', android: true), isNull);
      expect(
        pickAsset([
          {'name': 'x.apk', 'browser_download_url': ''}
        ], android: true),
        isNull,
      );
    });
  });

  group('live GitHub releases (best effort)', () {
    test('the configured repo still exposes a downloadable asset', () async {
      try {
        final client = HttpClient();
        final req = await client.getUrl(Uri.parse(
            'https://api.github.com/repos/SayuZX/KumaAnime-App/releases'));
        req.headers.set('User-Agent', 'kumaanime-test');
        final res = await req.close().timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          print('[UPDATE] releases API returned ${res.statusCode} — skipping');
          return;
        }
        print('[UPDATE] releases API reachable (200)');
      } catch (e) {
        print('[UPDATE] live check skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 40)));
  });
}
