import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'anilist.dart';
import 'anime_repos.dart';
import 'intro_db.dart' show Segment;
import 'net.dart';
import 'sources.dart' show StreamSource;
import 'stream_proxy.dart';
import 'subtitles.dart' show SubtitleTrack;

/// Built-in anime streaming server (AnimeWorld) + user-installed Mangayomi JS repo extensions.
class AnimeServer {
  const AnimeServer(this.name, this._fetch, {required this.note, this.audio, this.adult = false, this.subtitles = false});
  final String name;

  /// What you get, for the Sources list: "Audio giapponese · sub ITA", "Doppiaggio italiano".
  final String note;

  /// Set when the server carries dubbed audio.
  final String? audio;
  final bool adult;

  /// Comes with external subtitle files.
  final bool subtitles;
  final Future<AnimeStream?> Function(Anime a, int episode) _fetch;

  /// The stream for episode [episode] of [a]; null when this server doesn't have it.
  Future<AnimeStream?> fetch(Anime a, int episode) async {
    try {
      final s = await _fetch(a, episode).timeout(const Duration(seconds: 25));
      // the relay sends each host the headers it insists on
      if (s != null) StreamProxy.instance.useHeaders(s.source.url, s.source.headers);
      return s;
    } catch (_) {
      return null;
    }
  }
}

/// Anime servers for [a]: built-in AnimeWorld (sub ITA + ITA dub) followed by any enabled
/// Mangayomi-compatible JS extensions installed from the user's Anime Repositories.
List<AnimeServer> animeServersFor(Anime a) => [
      ...animeServers,
      for (final ext in AnimeRepos.activeServers())
        if (!ext.adult || a.isAdult) ext,
    ];

const animeServers = [
  AnimeServer('AnimeWorld', _animeWorldSub, note: 'Audio giapponese · sub ITA'),
  AnimeServer('AnimeWorld ITA', _animeWorldDub, note: 'Doppiaggio italiano', audio: 'Italian'),
];

/// An anime in the player: the title, how many episodes are out (for "next") and their names.
class AnimeTarget {
  const AnimeTarget(this.anime, {this.episodes, this.names = const {}});
  final Anime anime;
  final int? episodes;
  final Map<int, String> names;
}

/// One episode's stream from one server, with the subtitles and skip times that came with it.
class AnimeStream {
  const AnimeStream(this.source, {this.subtitles = const [], this.segments = const []});
  final StreamSource source;
  final List<SubtitleTrack> subtitles;
  final List<Segment> segments; // intro, credits
}

const _ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';

StreamSource _source(String server, String url, String referer, String origin, {String? audio, List<({String label, String url})> qualities = const []}) =>
    StreamSource(
      url: url,
      server: server,
      quality: '',
      referrer: referer,
      userAgent: _ua,
      headers: {'Referer': referer, 'Origin': origin, 'User-Agent': _ua},
      hls: !url.contains('.mp4'),
      audio: audio,
      qualities: qualities,
    );

// ── AnimeWorld (resilient domain failover + 3-tier AniList / MAL / fuzzy-title matching) ──

abstract final class _AnimeWorld {
  static const _domains = ['https://www.animeworld.ac', 'https://www.animeworld.so'];
  static String _base = _domains.first;
  static final _cookies = <String, String>{};
  static String? _csrf;
  static Future<void>? _starting;
  static final _paths = <String, String>{}; // "<anilist id>/<dub>" -> /play/<link>.<id>

  static Map<String, String> _headers({bool api = false}) => {
    'User-Agent': _ua,
    'Accept-Language': 'it-IT,it;q=0.9',
    'Referer': '$_base/',
    if (_cookies.isNotEmpty) 'Cookie': _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    if (api) ...{'Accept': 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest', 'csrf-token': ?_csrf},
  };

  static void _keepCookies(http.BaseResponse r) {
    final raw = r.headers['set-cookie'];
    if (raw == null) return;
    for (final part in raw.split(RegExp(r',(?=\s*[A-Za-z0-9_\-.]+=)'))) {
      final kv = part.split(';').first.trim();
      final i = kv.indexOf('=');
      if (i > 0) _cookies[kv.substring(0, i)] = kv.substring(i + 1);
    }
  }

  /// Handshake with home page: solves SecurityAW cookie script, grabs csrf-token, fails over across domains.
  static Future<void> _start() async {
    final cookieRe = RegExp(r'document\.cookie\s*=\s*"(.+?)=(.+?)(\s*;\s*path=.+?)?"\s*;');
    final csrfRe = RegExp(r'<meta[^>]*id="csrf-token"[^>]*content="([^"]*)"');
    for (final domain in [_base, ..._domains.where((d) => d != _base)]) {
      _base = domain;
      try {
        for (var i = 0; i < 3; i++) {
          final r = await netClient.get(Uri.parse('$_base/'), headers: _headers()).timeout(const Duration(seconds: 12));
          _keepCookies(r);
          final body = utf8.decode(r.bodyBytes, allowMalformed: true);
          final c = cookieRe.firstMatch(body);
          if (c != null && _cookies[c.group(1)!] != c.group(2)) {
            _cookies[c.group(1)!] = c.group(2)!;
            continue;
          }
          final t = csrfRe.firstMatch(body);
          if (t != null) _csrf = t.group(1);
          if (r.statusCode == 200) return;
        }
      } catch (_) {}
    }
  }

  static Future<void> _ready({bool again = false}) {
    if (again) _starting = null;
    return _starting ??= _start().catchError((Object _) => _starting = null);
  }

  static Future<String> _page(String path) async {
    await _ready();
    var r = await netClient.get(Uri.parse('$_base$path'), headers: _headers()).timeout(const Duration(seconds: 12));
    _keepCookies(r);
    var body = utf8.decode(r.bodyBytes, allowMalformed: true);
    if (body.contains('document.cookie') && !body.contains('li class="episode')) {
      await _ready(again: true);
      r = await netClient.get(Uri.parse('$_base$path'), headers: _headers()).timeout(const Duration(seconds: 12));
      _keepCookies(r);
      body = utf8.decode(r.bodyBytes, allowMalformed: true);
    }
    if (r.statusCode != 200) throw StateError('AnimeWorld: HTTP ${r.statusCode}');
    return body;
  }

  static Future<Map<String, dynamic>> _api(String path, {bool post = false}) async {
    await _ready();
    Future<http.Response> ask() => (post
            ? netClient.post(Uri.parse('$_base$path'), headers: _headers(api: true))
            : netClient.get(Uri.parse('$_base$path'), headers: _headers(api: true)))
        .timeout(const Duration(seconds: 12));
    var r = await ask();
    _keepCookies(r);
    if (r.statusCode != 200 || !r.body.trimLeft().startsWith('{')) {
      await _ready(again: true);
      r = await ask();
      _keepCookies(r);
    }
    if (r.statusCode != 200) throw StateError('AnimeWorld: HTTP ${r.statusCode}');
    return json.decode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  static List<String> _searchTerms(Anime a) {
    final out = <String>[];
    void add(String s) {
      final v = s.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (v.length >= 2 && !out.contains(v)) out.add(v);
    }

    String? extractSeasonNum(String s) {
      final m = RegExp(r'\b(?:season|stagione|part|parte|cour)\s*(\d+)\b', caseSensitive: false).firstMatch(s) ??
          RegExp(r'\b(\d+)(?:st|nd|rd|th)\s+season\b', caseSensitive: false).firstMatch(s) ??
          RegExp(r'\bS(\d+)\b').firstMatch(s);
      if (m != null) return m.group(1);
      if (RegExp(r'\bII\b').hasMatch(s)) return '2';
      if (RegExp(r'\bIII\b').hasMatch(s)) return '3';
      if (RegExp(r'\bIV\b').hasMatch(s)) return '4';
      return null;
    }

    for (final raw in [a.romaji, a.english, ...a.synonyms]) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final base = t
          .replaceAll(RegExp(r'\s*[:\-–—].+$'), '')
          .replaceAll(RegExp(r'\s*\(.+?\)\s*'), ' ')
          .replaceAll(RegExp(r'\b(?:season|stagione|part|parte|cour)\s*\d+\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b\d+(?:st|nd|rd|th)\s+season\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b(?:II|III|IV|S\d+)\b'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final seasonNum = extractSeasonNum(t);
      // AnimeWorld names sequels "<Title> 2" (NOT "<Title> Season 2" / "2nd Season"), and
      // /api/search/v2 caps results at 5 — putting "<base> <N>" first finds sequels immediately!
      if (seasonNum != null && base.length >= 2) {
        add('$base $seasonNum');
      }
      add(t);
      if (base.length >= 2) add(base);
    }
    return out.take(6).toList();
  }

  static Set<String> _words(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').split(' ').where((w) => w.length > 1 || RegExp(r'\d').hasMatch(w)).toSet();

  static double _similarity(String a, String b) {
    final wa = _words(a), wb = _words(b);
    final u = wa.union(wb).length;
    return u == 0 ? 0.0 : wa.intersection(wb).length / u;
  }

  /// Fallback HTML search on `/search?keyword=...` (unlike `/api/search/v2`, not capped at 5 results).
  /// Verifies the candidate page contains `anilist.co/anime/<id>` (or MAL id) so sequels never mismatch.
  static Future<String?> _htmlSearchPath(Anime a, bool dub, List<String> terms) async {
    final query = terms.lastWhere((t) => t.length >= 2, orElse: () => a.title);
    try {
      final html = await _page('/search?keyword=${Uri.encodeQueryComponent(query)}');
      final doc = html_parser.parse(html);
      final seen = <String>{};
      final links = <({String path, String name, bool isDub})>[];
      for (final el in doc.querySelectorAll('.film-list a.name')) {
        final href = el.attributes['href'] ?? '';
        if (!href.startsWith('/play/') || !seen.add(href)) continue;
        final name = el.text.trim();
        final isDub = name.contains('(ITA)') || href.contains('-ita.');
        if (isDub == dub) links.add((path: href, name: name, isDub: isDub));
      }
      if (links.isEmpty) return null;

      // Sort candidates by title similarity to the anime (including synthesized "<base> <N>" terms!)
      double rank(String name) {
        var best = 0.0;
        for (final t in terms) {
          final s = _similarity(name.replaceAll('(ITA)', ''), t);
          if (s > best) best = s;
        }
        return best;
      }

      links.sort((x, y) => rank(y.name).compareTo(rank(x.name)));
      for (final cand in links.take(5)) {
        try {
          final page = await _page(cand.path);
          if (page.contains('anilist.co/anime/${a.id}') ||
              (a.idMal != null && page.contains('myanimelist.net/anime/${a.idMal}'))) {
            return cand.path;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return null;
  }

  /// Finds the AnimeWorld page path for [a] (AniList ID → MAL ID → HTML full-search verified by AniList ID → fuzzy title).
  static Future<String?> _path(Anime a, bool dub) async {
    final key = '${a.id}/$dub';
    final cached = _paths[key];
    if (cached != null) return cached;

    final terms = _searchTerms(a);
    final candidates = <Map>[];
    final seen = <String>{};

    for (final q in terms) {
      try {
        final d = await _api('/api/search/v2?keyword=${Uri.encodeQueryComponent(q)}', post: true);
        for (final x in (d['animes'] as List? ?? const []).whereType<Map>()) {
          final isDub = '${x['dub']}' != '0' && x['dub'] != false && x['dub'] != null;
          final link = x['link'] as String?;
          final ident = x['identifier'] as String?;
          if (link == null || ident == null) continue;

          // Tier 1: Exact AniList ID match
          if ('${x['anilistId']}' == '${a.id}' && isDub == dub) {
            final p = '/play/$link.$ident';
            _paths[key] = p;
            return p;
          }
          // Tier 2: Exact MAL ID match
          if (a.idMal != null && '${x['malId']}' == '${a.idMal}' && isDub == dub) {
            final p = '/play/$link.$ident';
            _paths[key] = p;
            return p;
          }
          if (isDub == dub && seen.add('$link.$ident')) {
            candidates.add(x);
          }
        }
      } catch (_) {}
    }

    // Tier 3: Full HTML /search fallback (uncapped, verified by exact AniList/MAL link on the page)
    final htmlHit = await _htmlSearchPath(a, dub, terms);
    if (htmlHit != null) {
      _paths[key] = htmlHit;
      return htmlHit;
    }

    // Tier 4: Best fuzzy title (+ year) match among same-audio candidates
    final refTitles = [...terms, a.romaji, a.english, ...a.synonyms].where((t) => t.trim().isNotEmpty).toList();
    String? bestPath;
    var bestScore = 0.62;
    for (final x in candidates) {
      final names = ['${x['name'] ?? ''}', '${x['jtitle'] ?? ''}'].where((s) => s.trim().isNotEmpty);
      var s = 0.0;
      for (final n in names) {
        for (final r in refTitles) {
          final sim = _similarity(n, r);
          if (sim > s) s = sim;
        }
      }
      if (a.year != null && int.tryParse('${x['year'] ?? ''}') == a.year) {
        s += 0.12;
      }
      if (s > bestScore) {
        bestScore = s;
        bestPath = '/play/${x['link']}.${x['identifier']}';
      }
    }

    if (bestPath != null) _paths[key] = bestPath;
    return bestPath;
  }

  static Future<AnimeStream?> fetch(Anime a, int episode, {required bool dub}) async {
    final path = await _path(a, dub);
    if (path == null) return null;
    final doc = html_parser.parse(await _page(path));

    // Try AnimeWorld Server (9) first, then any other server exposing a direct grabber MP4
    final servers = [
      ...doc.querySelectorAll('div.server[data-name="9"]'),
      ...doc.querySelectorAll('div[class*="server"]').where((e) => e.attributes['data-name'] != '9'),
    ];

    for (final server in servers) {
      final links = server.querySelectorAll('li.episode > a');
      if (links.isEmpty) continue;
      final link = links.where((e) {
            final epNum = num.tryParse(e.attributes['data-episode-num'] ?? '');
            final altNum = num.tryParse(e.attributes['data-num'] ?? '');
            final txtNum = num.tryParse(e.text.trim());
            return epNum == episode || altNum == episode || txtNum == episode;
          }).firstOrNull ??
          (a.isMovie && episode == 1 && links.length == 1 ? links.first : null);
      final id = link?.attributes['data-id'];
      if (id == null) continue;
      try {
        final info = await _api('/api/episode/info?id=$id&alt=0');
        final url = info['grabber'] as String?;
        if (url != null && url.startsWith('http')) {
          return AnimeStream(_source(dub ? 'AnimeWorld ITA' : 'AnimeWorld', url, '$_base/', _base, audio: dub ? 'Italian' : null));
        }
      } catch (_) {}
    }
    return null;
  }
}

Future<AnimeStream?> _animeWorldSub(Anime a, int episode) => _AnimeWorld.fetch(a, episode, dub: false);
Future<AnimeStream?> _animeWorldDub(Anime a, int episode) => _AnimeWorld.fetch(a, episode, dub: true);
