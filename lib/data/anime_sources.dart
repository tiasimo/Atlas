import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'anilist.dart';
import 'intro_db.dart' show Segment;
import 'net.dart';
import 'sources.dart' show StreamSource;
import 'stream_proxy.dart';
import 'subtitles.dart' show SubtitleTrack;

/// Built-in anime streaming server (Atlas: AnimeWorld only — sub ITA & doppiaggio italiano).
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

/// Built-in anime servers for [a]: Atlas queries AnimeWorld only (sub ITA + ITA dub).
List<AnimeServer> animeServersFor(Anime a) => animeServers;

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

// ── AnimeWorld ──
//
// animeworld.ac, in Italian: Japanese audio with Italian subtitles burnt in, and the Italian dub
// as its own entry. Found through the site's own search API, which carries each entry's AniList
// id, so the match is exact. Plays the "AnimeWorld Server" (server 9): a straight MP4.
// Ported from MainKronos/AnimeWorld-API (the cookie check, the csrf token and the endpoints).

abstract final class _AnimeWorld {
  /// The site moves to a new domain from time to time; this is the one in use.
  static const base = 'https://www.animeworld.ac';
  static final _cookies = <String, String>{};
  static String? _csrf;
  static Future<void>? _starting;
  static final _paths = <String, Future<String?>>{}; // "<anilist id>/<dub>" -> /play/<link>.<id>

  static Map<String, String> _headers({bool api = false}) => {
    'User-Agent': _ua,
    'Accept-Language': 'it-IT,it;q=0.9',
    'Referer': '$base/',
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

  /// The home page: the cookie its check script sets, then the csrf token the API wants.
  static Future<void> _start() async {
    final cookieRe = RegExp(r'document\.cookie\s*=\s*"(.+?)=(.+?)(\s*;\s*path=.+?)?"\s*;');
    final csrfRe = RegExp(r'<meta[^>]*id="csrf-token"[^>]*content="([^"]*)"');
    for (var i = 0; i < 3; i++) {
      final r = await netClient.get(Uri.parse('$base/'), headers: _headers()).timeout(const Duration(seconds: 12));
      _keepCookies(r);
      final body = utf8.decode(r.bodyBytes, allowMalformed: true);
      final c = cookieRe.firstMatch(body);
      if (c != null && _cookies[c.group(1)!] != c.group(2)) {
        _cookies[c.group(1)!] = c.group(2)!;
        continue;
      }
      final t = csrfRe.firstMatch(body);
      if (t != null) _csrf = t.group(1);
      return;
    }
  }

  static Future<void> _ready({bool again = false}) {
    if (again) _starting = null;
    return _starting ??= _start().catchError((Object _) => _starting = null);
  }

  static Future<String> _page(String path) async {
    await _ready();
    var r = await netClient.get(Uri.parse('$base$path'), headers: _headers()).timeout(const Duration(seconds: 12));
    _keepCookies(r);
    var body = utf8.decode(r.bodyBytes, allowMalformed: true);
    if (body.contains('document.cookie') && !body.contains('li class="episode')) {
      await _ready(again: true);
      r = await netClient.get(Uri.parse('$base$path'), headers: _headers()).timeout(const Duration(seconds: 12));
      _keepCookies(r);
      body = utf8.decode(r.bodyBytes, allowMalformed: true);
    }
    if (r.statusCode != 200) throw StateError('AnimeWorld: HTTP ${r.statusCode}');
    return body;
  }

  static Future<Map<String, dynamic>> _api(String path, {bool post = false}) async {
    await _ready();
    Future<http.Response> ask() => (post
            ? netClient.post(Uri.parse('$base$path'), headers: _headers(api: true))
            : netClient.get(Uri.parse('$base$path'), headers: _headers(api: true)))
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

  /// The page of [a] on AnimeWorld (the dub's own entry when [dub]), by its AniList id.
  static Future<String?> _path(Anime a, bool dub) => _paths['${a.id}/$dub'] ??= (() async {
    final words = <String>{
      for (final t in [a.romaji, a.english, ...a.synonyms]) if (t.trim().isNotEmpty) t.trim(),
    };
    for (final q in words.take(3)) {
      final d = await _api('/api/search/v2?keyword=${Uri.encodeQueryComponent(q)}', post: true);
      for (final x in (d['animes'] as List? ?? const []).whereType<Map>()) {
        final isDub = '${x['dub']}' != '0' && x['dub'] != false && x['dub'] != null;
        if ('${x['anilistId']}' == '${a.id}' && isDub == dub && x['link'] != null && x['identifier'] != null) {
          return '/play/${x['link']}.${x['identifier']}';
        }
      }
    }
    return null;
  })().catchError((Object _) {
    _paths.remove('${a.id}/$dub');
    return null;
  });

  static Future<AnimeStream?> fetch(Anime a, int episode, {required bool dub}) async {
    final path = await _path(a, dub);
    if (path == null) return null;
    final doc = html_parser.parse(await _page(path));
    // the AnimeWorld Server (9) gives a straight file; the others are embeds
    final server = doc.querySelector('div.server[data-name="9"]') ??
        doc.querySelectorAll('div[class*="server"]').where((e) => e.attributes['data-name'] == '9').firstOrNull;
    if (server == null) return null;
    final link = server
        .querySelectorAll('li.episode > a')
        .where((e) => num.tryParse(e.attributes['data-episode-num'] ?? '') == episode)
        .firstOrNull;
    final id = link?.attributes['data-id'];
    if (id == null) return null;
    final info = await _api('/api/episode/info?id=$id&alt=0');
    final url = info['grabber'] as String?;
    if (url == null || !url.startsWith('http')) return null;
    return AnimeStream(_source(dub ? 'AnimeWorld ITA' : 'AnimeWorld', url, '$base/', base, audio: dub ? 'Italian' : null));
  }
}

Future<AnimeStream?> _animeWorldSub(Anime a, int episode) => _AnimeWorld.fetch(a, episode, dub: false);
Future<AnimeStream?> _animeWorldDub(Anime a, int episode) => _AnimeWorld.fetch(a, episode, dub: true);
