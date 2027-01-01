import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/services/settings_updates.dart';

/// Live GitHub Releases update checker for Vyn Mobile (`kienit2407/vyn-music`).
class LiveUpdatesService {
  LiveUpdatesService({
    Uri? latestReleaseUri,
    HttpClient Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 8),
  }) : _latestReleaseUri =
           latestReleaseUri ??
           Uri.parse(
             'https://api.github.com/repos/kienit2407/vyn-music/releases/latest',
           ),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _timeout = timeout;

  final Uri _latestReleaseUri;
  final HttpClient Function() _httpClientFactory;
  final Duration _timeout;

  Future<ReleaseCandidateEntity?> fetchLatestRelease() async {
    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(_latestReleaseUri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'VynMobile/1.1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(_timeout);
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;
      return parseGitHubReleaseJson(json);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static ReleaseCandidateEntity? parseGitHubReleaseJson(
    Map<String, dynamic> json,
  ) {
    final rawTag = (json['tag_name'] as String? ?? '').trim();
    if (rawTag.isEmpty) return null;
    final cleanVersion = rawTag.startsWith('v') ? rawTag.substring(1) : rawTag;
    final buildNumber = _semverToBuildNumber(cleanVersion);
    if (buildNumber == null) return null;

    final isPre = json['prerelease'] == true || cleanVersion.contains('-');
    final notes = (json['body'] as String? ?? '').trim();
    final assets = json['assets'] is List ? json['assets'] as List : const [];
    final abis = <String>{};
    for (final a in assets) {
      if (a is! Map<String, dynamic>) continue;
      final name = (a['name'] as String? ?? '').toLowerCase();
      if (name.contains('arm64')) abis.add('arm64-v8a');
      if (name.contains('armeabi-v7a') || name.contains('armv7')) {
        abis.add('armeabi-v7a');
      }
      if (name.endsWith('.ipa')) abis.add('ios-arm64');
    }
    if (abis.isEmpty) {
      abis.addAll(const <String>['arm64-v8a', 'armeabi-v7a', 'ios-arm64']);
    }

    return ReleaseCandidateEntity(
      version: cleanVersion,
      buildNumber: buildNumber,
      channel: isPre
          ? ReleaseChannelKind.preRelease
          : ReleaseChannelKind.stable,
      distributionChannel: DistributionChannelKind.sideloadDirect,
      supportedAbis: abis.toList(growable: false),
      releaseNotes: notes,
    );
  }

  static int? _semverToBuildNumber(String version) {
    final core = version.split('-').first;
    final parts = core.split('.');
    if (parts.length < 3) return null;
    final major = int.tryParse(parts[0]);
    final minor = int.tryParse(parts[1]);
    final patch = int.tryParse(parts[2]);
    if (major == null || minor == null || patch == null) return null;
    return major * 10000 + minor * 100 + patch;
  }
}
