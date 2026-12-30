import 'dart:async';
import 'dart:convert';

import 'package:flutter_js/flutter_js.dart';

import 'anilist.dart';
import 'anime_repos.dart';
import 'anime_sources.dart';
import 'net.dart';
import 'sources.dart' show StreamSource;
import 'subtitles.dart' show SubtitleTrack, subtitleTrack;

const _ua =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';

/// Executes Mangayomi-compatible JavaScript anime extensions (MProvider / Client / Document / parseHtml)
/// inside an isolated QuickJS runtime, routing every HTTP request through Atlas's DoH-resilient [netClient].
abstract final class AnimeJsRuntime {
  /// Cached detail episodes per "(ext.id)/(anime.id)" so switching episodes is instant.
  static final _detailCache = <String, List<({String name, String url})>>{};

  static void clearCache() => _detailCache.clear();

  static Future<AnimeStream?> fetchStream(AnimeExtension ext, Anime a, int episode) async {
    final code = ext.cachedCode;
    if (code == null || code.trim().isEmpty) return null;

    final rt = getJavascriptRuntime();
    Timer? pump;
    try {
      // HTTP bridge: every JS Client.get / Client.post runs through Atlas's resilient netClient (with DoH!)
      rt.onMessage('atlas_http', (dynamic raw) async {
        try {
          final req = raw is String ? json.decode(raw) as Map<String, dynamic> : Map<String, dynamic>.from(raw as Map);
          final method = ('${req['method'] ?? 'GET'}').toUpperCase();
          final url = '${req['url'] ?? ''}';
          if (!url.startsWith('http')) {
            return json.encode({'statusCode': 0, 'body': '', 'headers': <String, String>{}});
          }
          final hdr = <String, String>{'User-Agent': _ua};
          final inHdr = req['headers'];
          if (inHdr is Map) {
            for (final e in inHdr.entries) {
              if (e.value != null) hdr['${e.key}'] = '${e.value}';
            }
          }
          final uri = Uri.parse(url);
          final body = req['body'];
          final res = switch (method) {
            'POST' => await netClient
                .post(uri, headers: hdr, body: body is String ? body : (body != null ? json.encode(body) : null))
                .timeout(const Duration(seconds: 14)),
            'HEAD' => await netClient.head(uri, headers: hdr).timeout(const Duration(seconds: 10)),
            _ => await netClient.get(uri, headers: hdr).timeout(const Duration(seconds: 14)),
          };
          return json.encode({
            'statusCode': res.statusCode,
            'body': utf8.decode(res.bodyBytes, allowMalformed: true),
            'headers': res.headers,
          });
        } catch (e) {
          return json.encode({'statusCode': 0, 'body': '', 'headers': <String, String>{}, 'error': '$e'});
        }
      });

      // Keep QuickJS microtasks draining while awaiting async HTTP Promises
      pump = Timer.periodic(const Duration(milliseconds: 12), (_) {
        try {
          rt.executePendingJob();
        } catch (_) {}
      });

      final sourceMeta = json.encode({
        'id': ext.id,
        'name': ext.name,
        'lang': ext.lang,
        'baseUrl': ext.baseUrl,
        'apiUrl': ext.apiUrl,
        'additionalParams': ext.additionalParams,
        'itemType': 1,
        'isManga': false,
      });

      final boot = rt.evaluate('$_mangayomiShim\nvar __ATLAS_SOURCE__ = $sourceMeta;\n$code\n;true;');
      if (boot.isError) return null;

      final cacheKey = '${ext.id}/${a.id}';
      var chapters = _detailCache[cacheKey];

      if (chapters == null || chapters.isEmpty) {
        final queries = _candidateQueries(a);
        String? matchedLink;

        for (final q in queries) {
          final rawSearch = await _evalAsyncJson(
            rt,
            '''(async function() {
              var p = __atlasCreateProvider();
              var r = await p.search(${json.encode(q)}, 1, []);
              return JSON.stringify(r || {});
            })()''',
          );
          final list = (rawSearch?['list'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
          if (list.isEmpty) continue;
          final best = _bestSearchMatch(list, a);
          if (best != null && '${best['link'] ?? ''}'.isNotEmpty) {
            matchedLink = '${best['link']}';
            break;
          }
        }

        if (matchedLink == null) return null;

        final rawDetail = await _evalAsyncJson(
          rt,
          '''(async function() {
            var p = __atlasCreateProvider();
            var d = await p.getDetail(${json.encode(matchedLink)});
            return JSON.stringify(d || {});
          })()''',
        );
        final rawChapters = (rawDetail?['chapters'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
        if (rawChapters.isEmpty) return null;

        chapters = [
          for (final c in rawChapters)
            if ('${c['url'] ?? ''}'.isNotEmpty) (name: '${c['name'] ?? ''}', url: '${c['url']}'),
        ];
        if (chapters.isEmpty) return null;
        _detailCache[cacheKey] = chapters;
      }

      final epUrl = _pickEpisodeUrl(chapters, episode, movie: a.isMovie);
      if (epUrl == null) return null;

      final rawVideos = await _evalAsyncList(
        rt,
        '''(async function() {
          var p = __atlasCreateProvider();
          var v = await p.getVideoList(${json.encode(epUrl)});
          return JSON.stringify(Array.isArray(v) ? v : []);
        })()''',
      );
      if (rawVideos.isEmpty) return null;

      return _toAnimeStream(ext, rawVideos);
    } catch (_) {
      return null;
    } finally {
      pump?.cancel();
      try {
        rt.dispose();
      } catch (_) {}
    }
  }

  static Future<Map<String, dynamic>?> _evalAsyncJson(JavascriptRuntime rt, String expr) async {
    final res = await rt.evaluateAsync(expr);
    rt.executePendingJob();
    final resolved = await rt.handlePromise(res).timeout(const Duration(seconds: 18));
    if (resolved.isError) return null;
    final txt = resolved.stringResult.trim();
    if (txt.isEmpty || txt == 'null' || txt == 'undefined') return null;
    final decoded = json.decode(txt);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  static Future<List<Map<String, dynamic>>> _evalAsyncList(JavascriptRuntime rt, String expr) async {
    final res = await rt.evaluateAsync(expr);
    rt.executePendingJob();
    final resolved = await rt.handlePromise(res).timeout(const Duration(seconds: 20));
    if (resolved.isError) return const [];
    final txt = resolved.stringResult.trim();
    if (txt.isEmpty || txt == 'null' || txt == 'undefined') return const [];
    final decoded = json.decode(txt);
    if (decoded is! List) return const [];
    return [for (final item in decoded) if (item is Map) Map<String, dynamic>.from(item)];
  }

  static List<String> _candidateQueries(Anime a) {
    final out = <String>[];
    void add(String s) {
      final clean = s.trim();
      if (clean.length >= 2 && !out.contains(clean)) out.add(clean);
    }

    for (final raw in [a.romaji, a.english, ...a.synonyms]) {
      add(raw);
      final stripped = raw
          .replaceAll(RegExp(r'\s*[:\-–—].+$'), '')
          .replaceAll(RegExp(r'\s*\(.+?\)\s*'), ' ')
          .replaceAll(RegExp(r'\b(season|part|cour)\s*\d+\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b\d+(st|nd|rd|th)\s+season\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      add(stripped);
    }
    return out.take(4).toList();
  }

  static Set<String> _tokens(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').split(' ').where((w) => w.length > 1 || RegExp(r'\d').hasMatch(w)).toSet();

  static Map? _bestSearchMatch(List<Map> items, Anime a) {
    final titles = [a.romaji, a.english, ...a.synonyms].where((t) => t.trim().isNotEmpty).toList();
    Map? best;
    var bestScore = 0.0;
    for (final item in items) {
      final name = '${item['name'] ?? ''}';
      if (name.trim().isEmpty) continue;
      final w = _tokens(name);
      for (final t in titles) {
        final q = _tokens(t);
        final u = w.union(q).length;
        final j = u == 0 ? 0.0 : w.intersection(q).length / u;
        if (j > bestScore) {
          bestScore = j;
          best = item;
        }
      }
    }
    return bestScore >= 0.35 ? best : items.firstOrNull;
  }

  static String? _pickEpisodeUrl(List<({String name, String url})> chapters, int episode, {required bool movie}) {
    if (movie && episode == 1 && chapters.length == 1) return chapters.first.url;

    // 1. Explicit episode number match in chapter name (e.g. "Episode 3", "Ep. 03", "3 - Title")
    final numRe = RegExp(r'(?:ep(?:isode|isodio)?\.?\s*|^|#)(\d+(?:\.\d+)?)', caseSensitive: false);
    for (final c in chapters) {
      final m = numRe.firstMatch(c.name.trim());
      if (m != null && double.tryParse(m.group(1)!) == episode) return c.url;
    }
    // 2. Fallback: any standalone number in chapter name
    for (final c in chapters) {
      for (final m in RegExp(r'\b(\d+)\b').allMatches(c.name)) {
        if (int.tryParse(m.group(1)!) == episode) return c.url;
      }
    }
    // 3. Fallback by position (Mangayomi chapters are typically newest-first, so reverse if first > last)
    final firstNum = int.tryParse(RegExp(r'\d+').firstMatch(chapters.first.name)?.group(0) ?? '');
    final lastNum = int.tryParse(RegExp(r'\d+').firstMatch(chapters.last.name)?.group(0) ?? '');
    final ordered = (firstNum != null && lastNum != null && firstNum > lastNum) ? chapters.reversed.toList() : chapters;
    if (episode >= 1 && episode <= ordered.length) return ordered[episode - 1].url;
    return null;
  }

  static AnimeStream? _toAnimeStream(AnimeExtension ext, List<Map<String, dynamic>> rawVideos) {
    final valid = <Map<String, dynamic>>[
      for (final v in rawVideos)
        if ('${v['url'] ?? v['originalUrl'] ?? ''}'.startsWith('http')) v,
    ];
    if (valid.isEmpty) return null;

    int resRank(String q) {
      final m = RegExp(r'(\d{3,4})p', caseSensitive: false).firstMatch(q);
      return int.tryParse(m?.group(1) ?? '') ?? 0;
    }

    valid.sort((a, b) => resRank('${b['quality'] ?? ''}').compareTo(resRank('${a['quality'] ?? ''}')));
    final primary = valid.first;
    final url = '${primary['url'] ?? primary['originalUrl']}';
    final quality = '${primary['quality'] ?? ''}';

    final headers = <String, String>{'User-Agent': _ua, 'Referer': '${ext.baseUrl}/', 'Origin': ext.baseUrl};
    final inHdr = primary['headers'];
    if (inHdr is Map) {
      for (final e in inHdr.entries) {
        if (e.value != null) headers['${e.key}'] = '${e.value}';
      }
    }

    final qualities = <({String label, String url})>[
      for (final v in valid)
        if ('${v['url'] ?? v['originalUrl'] ?? ''}'.startsWith('http'))
          (label: '${v['quality'] ?? 'Auto'}', url: '${v['url'] ?? v['originalUrl']}'),
    ];

    final subs = <SubtitleTrack>[];
    final seenSub = <String>{};
    for (final v in valid) {
      for (final (i, s) in ((v['subtitles'] as List?) ?? const []).whereType<Map>().indexed) {
        final file = '${s['file'] ?? s['url'] ?? ''}';
        if (!file.startsWith('http') || !seenSub.add(file)) continue;
        final label = '${s['label'] ?? 'Sub'}';
        subs.add(subtitleTrack('ext-${ext.id}-$i', ext.name, label, file, format: file.contains('.srt') ? 'srt' : 'vtt'));
      }
    }

    return AnimeStream(
      StreamSource(
        url: url,
        server: ext.name,
        quality: quality,
        referrer: headers['Referer'] ?? '${ext.baseUrl}/',
        userAgent: headers['User-Agent'] ?? _ua,
        headers: headers,
        hls: !url.contains('.mp4'),
        audio: ext.lang.toLowerCase() == 'it' ? 'Italian' : null,
        qualities: qualities.length > 1 ? qualities : const [],
      ),
      subtitles: subs,
    );
  }
}

/// Mangayomi-compatible JS runtime shim (MProvider, Client, synchronous HTML Document/Element CSS engine,
/// SharedPreferences, String helpers, atob/btoa, unpackJs).
const _mangayomiShim = r'''
var console = { log: function(){}, warn: function(){}, error: function(){} };

if (!String.prototype.substringAfter) {
  String.prototype.substringAfter = function(d) {
    var i = this.indexOf(d);
    return i === -1 ? this.toString() : this.substring(i + d.length);
  };
}
if (!String.prototype.substringBefore) {
  String.prototype.substringBefore = function(d) {
    var i = this.indexOf(d);
    return i === -1 ? this.toString() : this.substring(0, i);
  };
}
if (!String.prototype.substringAfterLast) {
  String.prototype.substringAfterLast = function(d) {
    var i = this.lastIndexOf(d);
    return i === -1 ? this.toString() : this.substring(i + d.length);
  };
}
if (!String.prototype.substringBeforeLast) {
  String.prototype.substringBeforeLast = function(d) {
    var i = this.lastIndexOf(d);
    return i === -1 ? this.toString() : this.substring(0, i);
  };
}

var __b64chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
if (typeof atob === 'undefined') {
  function atob(input) {
    var str = String(input).replace(/[=]+$/, '');
    var output = '';
    for (var bc = 0, bs, buffer, idx = 0; (buffer = str.charAt(idx++)); ~buffer && (bs = bc % 4 ? bs * 64 + buffer : buffer, bc++ % 4) ? (output += String.fromCharCode(255 & (bs >> ((-2 * bc) & 6)))) : 0) {
      buffer = __b64chars.indexOf(buffer);
    }
    return output;
  }
}
if (typeof btoa === 'undefined') {
  function btoa(input) {
    var str = String(input), output = '';
    for (var block, charCode, idx = 0, map = __b64chars; str.charAt(idx | 0) || (map = '=', idx % 1); output += map.charAt(63 & (block >> (8 - (idx % 1) * 8)))) {
      charCode = str.charCodeAt(idx += 3 / 4);
      block = (block << 8) | charCode;
    }
    return output;
  }
}

function unpackJs(code) {
  try {
    var m = /eval\(function\(p,a,c,k,e,[dr]\)\{[\s\S]+?\}\('([\s\S]+?)',\s*(\d+),\s*(\d+),\s*'([\s\S]+?)'\.split\('\|'\)/.exec(code);
    if (!m) return code;
    var p = m[1], a = parseInt(m[2], 10), c = parseInt(m[3], 10), k = m[4].split('|');
    function base(n) { return (n < a ? '' : base(parseInt(n / a, 10))) + ((n = n % a) > 35 ? String.fromCharCode(n + 29) : n.toString(36)); }
    while (c--) { if (k[c]) p = p.replace(new RegExp('\\b' + base(c) + '\\b', 'g'), k[c]); }
    return p;
  } catch (_) { return code; }
}

class SharedPreferences {
  get(key) { return null; }
}

class MProvider {
  constructor() {
    this.source = typeof __ATLAS_SOURCE__ !== 'undefined' ? __ATLAS_SOURCE__ : {};
  }
  get supportsLatest() { return true; }
  getHeaders(url) { return {}; }
  getSourcePreferences() { return []; }
}

class Client {
  constructor(opts) { this._opts = opts || {}; }
  async _req(method, url, headersOrOpts, body) {
    var hdr = {};
    if (headersOrOpts && typeof headersOrOpts === 'object') {
      hdr = headersOrOpts.headers ? headersOrOpts.headers : headersOrOpts;
      if (body === undefined && headersOrOpts.body !== undefined) body = headersOrOpts.body;
    }
    var raw = await sendMessage('atlas_http', JSON.stringify({ method: method, url: String(url), headers: hdr, body: body }));
    try { return typeof raw === 'string' ? JSON.parse(raw) : (raw || { statusCode: 0, body: '', headers: {} }); }
    catch (_) { return { statusCode: 0, body: String(raw || ''), headers: {} }; }
  }
  async get(url, headers) { return this._req('GET', url, headers); }
  async post(url, headers, body) { return this._req('POST', url, headers, body); }
  async head(url, headers) { return this._req('HEAD', url, headers); }
}

// Lightweight synchronous HTML DOM + CSS selector engine for Mangayomi JS extensions
var __VOID_TAGS = { area:1, base:1, br:1, col:1, embed:1, hr:1, img:1, input:1, link:1, meta:1, param:1, source:1, track:1, wbr:1 };

function __decodeEntities(s) {
  return String(s || '')
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&nbsp;/g, ' ');
}

function __parseAttrs(raw) {
  var attrs = {}, re = /([a-zA-Z0-9_:\-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g, m;
  while ((m = re.exec(raw)) !== null) {
    attrs[m[1].toLowerCase()] = __decodeEntities(m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : (m[4] !== undefined ? m[4] : '')));
  }
  return attrs;
}

function __parseHtmlTree(html) {
  var root = new MElement('#root', {}, null);
  var stack = [root];
  var re = /<!--[\s\S]*?-->|<\/([a-zA-Z0-9\-]+)\s*>|<([a-zA-Z0-9\-]+)([^>]*?)(\/?)>/g;
  var last = 0, m;
  var str = String(html || '');
  while ((m = re.exec(str)) !== null) {
    if (m.index > last) {
      stack[stack.length - 1]._nodes.push(str.slice(last, m.index));
    }
    last = re.lastIndex;
    if (m[0].startsWith('<!--')) continue;
    if (m[1]) {
      var closeTag = m[1].toLowerCase();
      for (var i = stack.length - 1; i > 0; i--) {
        if (stack[i].tagName === closeTag) { stack.length = i; break; }
      }
    } else if (m[2]) {
      var tag = m[2].toLowerCase();
      var selfClose = !!m[4] || !!__VOID_TAGS[tag];
      var el = new MElement(tag, __parseAttrs(m[3] || ''), stack[stack.length - 1]);
      stack[stack.length - 1]._nodes.push(el);
      stack[stack.length - 1].children.push(el);
      if (!selfClose) {
        if (tag === 'script' || tag === 'style') {
          var endRe = new RegExp('<\\/' + tag + '\\s*>', 'i');
          var rest = str.slice(last);
          var em = endRe.exec(rest);
          if (em) {
            el._nodes.push(rest.slice(0, em.index));
            last += em.index + em[0].length;
            re.lastIndex = last;
          }
        } else {
          stack.push(el);
        }
      }
    }
  }
  if (last < str.length) stack[stack.length - 1]._nodes.push(str.slice(last));
  return root;
}

function __matchesSimple(el, part) {
  var p = part.trim();
  if (!p || p === '*') return true;
  var containsM = /:contains\((['"]?)(.*?)\1\)/.exec(p);
  if (containsM) {
    if (el.text.indexOf(containsM[2]) === -1) return false;
    p = p.replace(containsM[0], '');
  }
  var attrs = [];
  p = p.replace(/\[([^\]]+)\]/g, function(_, inner) { attrs.push(inner); return ''; });
  p = p.replace(/:[a-zA-Z\-]+(\([^)]*\))?/g, '');
  var idM = /#([a-zA-Z0-9_\-]+)/.exec(p);
  if (idM) { if (el.id !== idM[1]) return false; p = p.replace(idM[0], ''); }
  var classes = [];
  p = p.replace(/\.([a-zA-Z0-9_\-]+)/g, function(_, c) { classes.push(c); return ''; });
  var tag = p.trim().toLowerCase();
  if (tag && tag !== '*' && el.tagName !== tag) return false;
  if (classes.length) {
    var elClasses = (' ' + el.className + ' ');
    for (var i = 0; i < classes.length; i++) {
      if (elClasses.indexOf(' ' + classes[i] + ' ') === -1) return false;
    }
  }
  for (var j = 0; j < attrs.length; j++) {
    var am = /^([a-zA-Z0-9_:\-]+)(?:(\^=|\$=|\*=|=)(['"]?)(.*?)\3)?$/.exec(attrs[j].trim());
    if (!am) continue;
    var k = am[1].toLowerCase(), op = am[2], val = am[4];
    var got = el._attrs[k];
    if (got === undefined) return false;
    if (op === '=' && got !== val) return false;
    if (op === '*=' && got.indexOf(val) === -1) return false;
    if (op === '^=' && !got.startsWith(val)) return false;
    if (op === '$=' && !got.endsWith(val)) return false;
  }
  return true;
}

function __matchesChain(el, chain) {
  var tokens = chain.trim().replace(/\s*>\s*/g, ' > ').split(/\s+/);
  var cur = el;
  var idx = tokens.length - 1;
  if (!__matchesSimple(cur, tokens[idx])) return false;
  idx--;
  while (idx >= 0) {
    var direct = false;
    if (tokens[idx] === '>') { direct = true; idx--; }
    var target = tokens[idx];
    if (direct) {
      cur = cur.parent;
      if (!cur || cur.tagName === '#root' || !__matchesSimple(cur, target)) return false;
    } else {
      var found = false;
      var p = cur.parent;
      while (p && p.tagName !== '#root') {
        if (__matchesSimple(p, target)) { cur = p; found = true; break; }
        p = p.parent;
      }
      if (!found) return false;
    }
    idx--;
  }
  return true;
}

class MElement {
  constructor(tag, attrs, parent) {
    this.tagName = tag;
    this._attrs = attrs || {};
    this.parent = parent;
    this.children = [];
    this._nodes = [];
  }
  get id() { return this._attrs.id || ''; }
  get className() { return this._attrs['class'] || ''; }
  get getHref() { return this._attrs.href || ''; }
  get getSrc() { return this._attrs.src || this._attrs['data-src'] || ''; }
  attr(name) { return this._attrs[String(name).toLowerCase()] || ''; }
  get text() {
    var out = '';
    for (var i = 0; i < this._nodes.length; i++) {
      var n = this._nodes[i];
      out += typeof n === 'string' ? __decodeEntities(n) : n.text;
    }
    return out.replace(/\s+/g, ' ').trim();
  }
  get innerHtml() {
    var out = '';
    for (var i = 0; i < this._nodes.length; i++) {
      var n = this._nodes[i];
      out += typeof n === 'string' ? n : n.outerHtml;
    }
    return out;
  }
  get outerHtml() {
    if (this.tagName === '#root') return this.innerHtml;
    var a = '';
    for (var k in this._attrs) a += ' ' + k + '="' + this._attrs[k] + '"';
    return '<' + this.tagName + a + '>' + this.innerHtml + '</' + this.tagName + '>';
  }
  select(selector) {
    var groups = String(selector || '').split(',');
    var res = [];
    function walk(node) {
      for (var i = 0; i < node.children.length; i++) {
        var ch = node.children[i];
        for (var g = 0; g < groups.length; g++) {
          if (__matchesChain(ch, groups[g])) { res.push(ch); break; }
        }
        walk(ch);
      }
    }
    walk(this);
    return res;
  }
  selectFirst(selector) {
    var all = this.select(selector);
    return all.length ? all[0] : null;
  }
}

class Document extends MElement {
  constructor(html) {
    var parsed = __parseHtmlTree(html);
    super('#root', {}, null);
    this.children = parsed.children;
    this._nodes = parsed._nodes;
    for (var i = 0; i < this.children.length; i++) this.children[i].parent = this;
  }
}

function parseHtml(html) { return new Document(html); }

function __atlasCreateProvider() {
  if (typeof DefaultExtension !== 'undefined') return new DefaultExtension();
  if (typeof Default !== 'undefined') return new Default();
  if (typeof Extension !== 'undefined') return new Extension();
  throw new Error('No MProvider class found in extension');
}
''';
