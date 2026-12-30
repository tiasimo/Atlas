import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'anime_js_runtime.dart';
import 'anime_sources.dart';
import 'net.dart';

const _ua =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';

/// One Mangayomi-compatible anime extension repository (`anime_index.json`).
@immutable
class AnimeRepo {
  const AnimeRepo({
    required this.url,
    required this.name,
    this.extensionCount = 0,
    this.lastError,
  });

  final String url;
  final String name;
  final int extensionCount;
  final String? lastError;

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'extensionCount': extensionCount,
      };

  factory AnimeRepo.fromJson(Map<String, dynamic> j) => AnimeRepo(
        url: '${j['url'] ?? ''}',
        name: '${j['name'] ?? ''}',
        extensionCount: (j['extensionCount'] as num?)?.toInt() ?? 0,
      );
}

/// One JavaScript anime extension parsed from a Mangayomi-compatible `anime_index.json` repo.
@immutable
class AnimeExtension {
  const AnimeExtension({
    required this.id,
    required this.repoUrl,
    required this.name,
    required this.lang,
    required this.baseUrl,
    required this.version,
    required this.sourceCodeUrl,
    this.iconUrl,
    this.apiUrl = '',
    this.additionalParams = '',
    this.isNsfw = false,
    this.enabled = true,
    this.cachedCode,
  });

  final int id;
  final String repoUrl;
  final String name;
  final String lang;
  final String baseUrl;
  final String version;
  final String sourceCodeUrl;
  final String? iconUrl;
  final String apiUrl;
  final String additionalParams;
  final bool isNsfw;
  final bool enabled;
  final String? cachedCode;

  AnimeExtension copyWith({
    String? version,
    String? baseUrl,
    String? sourceCodeUrl,
    bool? enabled,
    String? cachedCode,
  }) =>
      AnimeExtension(
        id: id,
        repoUrl: repoUrl,
        name: name,
        lang: lang,
        baseUrl: baseUrl ?? this.baseUrl,
        version: version ?? this.version,
        sourceCodeUrl: sourceCodeUrl ?? this.sourceCodeUrl,
        iconUrl: iconUrl,
        apiUrl: apiUrl,
        additionalParams: additionalParams,
        isNsfw: isNsfw,
        enabled: enabled ?? this.enabled,
        cachedCode: cachedCode ?? this.cachedCode,
      );

  Map<String, dynamic> toJson({bool includeCode = false}) => {
        'id': id,
        'repoUrl': repoUrl,
        'name': name,
        'lang': lang,
        'baseUrl': baseUrl,
        'version': version,
        'sourceCodeUrl': sourceCodeUrl,
        'iconUrl': iconUrl,
        'apiUrl': apiUrl,
        'additionalParams': additionalParams,
        'isNsfw': isNsfw,
        'enabled': enabled,
        if (includeCode && cachedCode != null) 'cachedCode': cachedCode,
      };

  factory AnimeExtension.fromIndexEntry(Map<String, dynamic> j, String repoUrl) {
    var codeUrl = '${j['sourceCodeUrl'] ?? ''}';
    if (codeUrl.isEmpty && '${j['pkgPath'] ?? ''}'.isNotEmpty) {
      final base = repoUrl.substring(0, repoUrl.lastIndexOf('/') + 1);
      codeUrl = '$base${j['pkgPath']}';
    }
    return AnimeExtension(
      id: (j['id'] as num?)?.toInt() ?? codeUrl.hashCode,
      repoUrl: repoUrl,
      name: '${j['name'] ?? 'Estensione'}',
      lang: '${j['lang'] ?? 'all'}'.toLowerCase(),
      baseUrl: '${j['baseUrl'] ?? ''}'.replaceAll(RegExp(r'/+$'), ''),
      version: '${j['version'] ?? '1.0.0'}',
      sourceCodeUrl: codeUrl,
      iconUrl: (j['iconUrl'] as String?)?.isNotEmpty == true ? j['iconUrl'] as String : null,
      apiUrl: '${j['apiUrl'] ?? ''}',
      additionalParams: '${j['additionalParams'] ?? ''}',
      isNsfw: j['isNsfw'] == true,
      enabled: j['enabled'] != false,
      cachedCode: j['cachedCode'] as String?,
    );
  }
}

/// Manages user-added Mangayomi-compatible JS anime repositories and installed extensions.
/// Completely separate from Stremio Addons (which remain untouched).
abstract final class AnimeRepos {
  static const _reposKey = 'atlas_anime_repos_v1';
  static const _installedKey = 'atlas_anime_exts_v1';

  /// Verified public community Mangayomi JS anime repository (1-tap quick add in UI).
  static const suggestedRepoUrl =
      'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/anime_index.json';

  static final repos = ValueNotifier<List<AnimeRepo>>(const []);
  static final catalog = ValueNotifier<List<AnimeExtension>>(const []);
  static final installed = ValueNotifier<List<AnimeExtension>>(const []);
  static final busy = ValueNotifier<bool>(false);

  static Future<void> initialize() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final rawRepos = sp.getString(_reposKey);
      if (rawRepos != null && rawRepos.isNotEmpty) {
        final decoded = json.decode(rawRepos);
        if (decoded is List) {
          repos.value = [for (final m in decoded.whereType<Map>()) AnimeRepo.fromJson(Map<String, dynamic>.from(m))];
        }
      }
      final rawExt = sp.getString(_installedKey);
      if (rawExt != null && rawExt.isNotEmpty) {
        final decoded = json.decode(rawExt);
        if (decoded is List) {
          installed.value = [
            for (final m in decoded.whereType<Map>())
              AnimeExtension.fromIndexEntry(Map<String, dynamic>.from(m), '${m['repoUrl'] ?? ''}'),
          ];
        }
      }
      if (repos.value.isNotEmpty) {
        unawaited(refreshAll());
      }
    } catch (_) {}
  }

  static Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_reposKey, json.encode([for (final r in repos.value) r.toJson()]));
    await sp.setString(_installedKey, json.encode([for (final e in installed.value) e.toJson(includeCode: true)]));
  }

  static String _normalizeRepoUrl(String input) {
    var u = input.trim();
    if (u.startsWith('https://github.com/') && u.contains('/blob/')) {
      u = u.replaceFirst('https://github.com/', 'https://raw.githubusercontent.com/').replaceFirst('/blob/', '/');
    }
    return u;
  }

  static String _repoDisplayName(String url) {
    try {
      final uri = Uri.parse(url);
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (uri.host == 'raw.githubusercontent.com' && segs.length >= 2) {
        return '${segs[0]}/${segs[1]}';
      }
      return uri.host;
    } catch (_) {
      return url;
    }
  }

  static Future<List<AnimeExtension>> _fetchIndex(String url) async {
    final r = await netClient.get(Uri.parse(url), headers: const {'User-Agent': _ua, 'Accept': 'application/json'}).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
    final decoded = json.decode(utf8.decode(r.bodyBytes, allowMalformed: true));
    if (decoded is! List) throw const FormatException('Il file JSON della repository non è una lista valida.');

    final out = <AnimeExtension>[];
    for (final raw in decoded.whereType<Map>()) {
      final m = Map<String, dynamic>.from(raw);
      final langCode = (m['sourceCodeLanguage'] as num?)?.toInt();
      final codeUrl = '${m['sourceCodeUrl'] ?? m['pkgPath'] ?? ''}';
      final isJs = langCode == 1 || codeUrl.toLowerCase().endsWith('.js');
      final itemType = (m['itemType'] as num?)?.toInt();
      final isAnime = itemType == 1 || (itemType == null && m['isManga'] != true);
      if (!isJs || !isAnime || codeUrl.isEmpty) continue;
      out.add(AnimeExtension.fromIndexEntry(m, url));
    }
    return out;
  }

  /// Adds a Mangayomi-compatible `anime_index.json` repository and fetches its JS anime extensions.
  static Future<int> addRepo(String rawUrl) async {
    final url = _normalizeRepoUrl(rawUrl);
    if (!url.startsWith('http')) throw const FormatException('Inserisci un link HTTPS valido (es. .../anime_index.json).');

    busy.value = true;
    try {
      final fetched = await _fetchIndex(url);
      final nextRepos = [
        for (final r in repos.value)
          if (r.url != url) r,
        AnimeRepo(url: url, name: _repoDisplayName(url), extensionCount: fetched.length),
      ];
      repos.value = nextRepos;

      final nextCatalog = [
        for (final e in catalog.value)
          if (e.repoUrl != url) e,
        ...fetched,
      ];
      catalog.value = nextCatalog;
      await _persist();
      return fetched.length;
    } finally {
      busy.value = false;
    }
  }

  static Future<void> removeRepo(String url) async {
    repos.value = [for (final r in repos.value) if (r.url != url) r];
    catalog.value = [for (final e in catalog.value) if (e.repoUrl != url) e];
    await _persist();
  }

  static Future<void> refreshAll() async {
    if (repos.value.isEmpty) return;
    busy.value = true;
    try {
      final updatedRepos = <AnimeRepo>[];
      final updatedCatalog = <AnimeExtension>[];
      for (final repo in repos.value) {
        try {
          final list = await _fetchIndex(repo.url);
          updatedRepos.add(AnimeRepo(url: repo.url, name: repo.name, extensionCount: list.length));
          updatedCatalog.addAll(list);
        } catch (e) {
          updatedRepos.add(AnimeRepo(url: repo.url, name: repo.name, extensionCount: repo.extensionCount, lastError: '$e'));
          updatedCatalog.addAll(catalog.value.where((e) => e.repoUrl == repo.url));
        }
      }
      repos.value = updatedRepos;
      catalog.value = updatedCatalog;

      // Auto-update installed extensions if a newer version exists in the refreshed catalog
      final byId = {for (final e in updatedCatalog) e.id: e};
      final nextInstalled = <AnimeExtension>[];
      for (final ext in installed.value) {
        final latest = byId[ext.id];
        if (latest != null && latest.version != ext.version) {
          try {
            final r = await netClient.get(Uri.parse(latest.sourceCodeUrl), headers: const {'User-Agent': _ua}).timeout(const Duration(seconds: 15));
            if (r.statusCode == 200) {
              nextInstalled.add(latest.copyWith(
                enabled: ext.enabled,
                cachedCode: utf8.decode(r.bodyBytes, allowMalformed: true),
              ));
              continue;
            }
          } catch (_) {}
        }
        nextInstalled.add(ext);
      }
      installed.value = nextInstalled;
      await _persist();
    } finally {
      busy.value = false;
    }
  }

  static Future<void> install(AnimeExtension ext) async {
    busy.value = true;
    try {
      final r = await netClient.get(Uri.parse(ext.sourceCodeUrl), headers: const {'User-Agent': _ua}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw StateError('Download estensione fallito (HTTP ${r.statusCode})');
      final code = utf8.decode(r.bodyBytes, allowMalformed: true);
      final saved = ext.copyWith(enabled: true, cachedCode: code);
      installed.value = [
        for (final e in installed.value)
          if (e.id != ext.id) e,
        saved,
      ];
      AnimeJsRuntime.clearCache();
      await _persist();
    } finally {
      busy.value = false;
    }
  }

  static Future<void> uninstall(int id) async {
    installed.value = [for (final e in installed.value) if (e.id != id) e];
    AnimeJsRuntime.clearCache();
    await _persist();
  }

  static Future<void> setEnabled(int id, bool enabled) async {
    installed.value = [
      for (final e in installed.value) e.id == id ? e.copyWith(enabled: enabled) : e,
    ];
    await _persist();
  }

  static bool isInstalled(int id) => installed.value.any((e) => e.id == id);

  /// Active installed JS extensions wrapped as [AnimeServer]s for the anime player.
  static List<AnimeServer> activeServers() => [
        for (final ext in installed.value)
          if (ext.enabled && (ext.cachedCode?.isNotEmpty ?? false))
            AnimeServer(
              ext.name,
              (anime, episode) => AnimeJsRuntime.fetchStream(ext, anime, episode),
              note: 'Repo JS · ${ext.lang.toUpperCase()} · v${ext.version}',
              audio: ext.lang.toLowerCase() == 'it' ? 'Italian' : null,
              adult: ext.isNsfw,
            ),
      ];
}
