import 'dart:async';
import 'dart:convert';
import 'package:webview_flutter/webview_flutter.dart';
import 'smart_paste_converter.dart';

class ChordScrapeOutcome {
  final String? chordProBody;
  final String? key;
  final String? sourceUrl;
  final String? error;

  const ChordScrapeOutcome({
    this.chordProBody,
    this.key,
    this.sourceUrl,
    this.error,
  });

  bool get success =>
      chordProBody != null && chordProBody!.trim().isNotEmpty;
}

class BackgroundChordScraper {
  final WebViewController controller;
  Completer<void>? _pageCompleter;

  BackgroundChordScraper(this.controller);

  static const _priorityDomains = [
    'ultimate-guitar.com',
    'e-chords.com',
    'chordify.net',
    'songsterr.com',
    'azchords.com',
    'guitartabs.cc',
    'chordsbase.com',
    'chordie.com',
    'guitaretab.com',
    'tabstabs.com',
  ];

  static const _searchEndpoints = [
    'https://html.duckduckgo.com/html/',
    'https://lite.duckduckgo.com/lite/',
  ];

  Future<void> initialize() async {
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (request) {
        final url = request.url;
        if (url == 'about:blank') return NavigationDecision.navigate;
        final uri = Uri.tryParse(url);
        if (uri == null) return NavigationDecision.prevent;
        final scheme = uri.scheme.toLowerCase();
        if (scheme == 'http' ||
            scheme == 'https' ||
            scheme == 'about' ||
            scheme == 'data') {
          return NavigationDecision.navigate;
        }
        return NavigationDecision.prevent;
      },
      onPageFinished: (url) {
        final c = _pageCompleter;
        if (c != null && !c.isCompleted) c.complete();
      },
      onWebResourceError: (error) {
        final c = _pageCompleter;
        if (c != null && !c.isCompleted) c.complete();
      },
    ));
  }

  Future<void> _loadAndWait(
    String url, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final c = Completer<void>();
    _pageCompleter = c;
    try {
      await controller.loadRequest(Uri.parse(url));
      await c.future.timeout(timeout, onTimeout: () {
        if (!c.isCompleted) c.complete();
      });
    } finally {
      _pageCompleter = null;
    }
  }

  Future<String?> _runJs(String js) async {
    try {
      final result = await controller.runJavaScriptReturningResult(js);
      if (result == null) return null;
      final s = result.toString();
      if (s == 'null' || s == 'undefined') return null;
      String decoded = s;
      if (s.startsWith('"') && s.endsWith('"')) {
        try {
          decoded = jsonDecode(s) as String;
        } catch (_) {
          decoded = s;
        }
      }
      if (decoded == 'null' || decoded == 'undefined') return null;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  List<String> _extractTargetUrls(List<String> rawHrefs) {
    final out = <String>[];
    final seen = <String>{};
    for (final h in rawHrefs) {
      String? target;
      if (h.contains('uddg=')) {
        try {
          final uri = Uri.parse(h);
          final uddg = uri.queryParameters['uddg'];
          if (uddg != null) {
            target = Uri.decodeComponent(uddg);
          }
        } catch (_) {
          final m = RegExp(r'uddg=([^&]+)').firstMatch(h);
          if (m != null) {
            try {
              target = Uri.decodeComponent(m.group(1)!);
            } catch (_) {}
          }
        }
      } else if (h.startsWith('http://') || h.startsWith('https://')) {
        target = h;
      }
      if (target == null) continue;
      if (target.startsWith('http://') || target.startsWith('https://')) {
        if (target.contains('duckduckgo.com')) continue;
        if (seen.add(target)) out.add(target);
      }
    }
    return out;
  }

  int _scoreUrl(String url) {
    final u = url.toLowerCase();
    int score = 0;
    if (u.contains('-tab-') ||
        u.contains('/tab/') ||
        u.contains('/tabs/') ||
        u.contains('fingerstyle')) {
      score -= 100;
    }
    if (u.contains('-chords-') ||
        u.contains('/chords/') ||
        u.contains('chords')) {
      score += 50;
    }
    final idx = _priorityDomains.indexWhere((d) => u.contains(d));
    if (idx != -1) score += (30 - idx);
    return score;
  }

  Future<ChordScrapeOutcome> fetch({
    required String artist,
    required String title,
    String? initialKey,
  }) async {
    final queries = <String>[
      '$artist $title chords -tab'.trim(),
      '$artist $title guitar chords'.trim(),
    ];

    List<String> urls = [];

    for (final query in queries) {
      for (final endpoint in _searchEndpoints) {
        final searchUrl = '$endpoint?q=${Uri.encodeComponent(query)}';
        try {
          await _loadAndWait(searchUrl);
          await Future.delayed(const Duration(milliseconds: 400));

          const extractHrefsJs = r'''
(function() {
  var hrefs = [];
  var links = document.querySelectorAll('a.result__a, a.result__url');
  for (var i = 0; i < links.length; i++) {
    var h = links[i].href || '';
    if (h) hrefs.push(h);
  }
  if (hrefs.length === 0) {
    var anchors = document.querySelectorAll('a');
    for (var j = 0; j < anchors.length; j++) {
      var h2 = anchors[j].href || '';
      if (h2 && (h2.indexOf('uddg=') !== -1 || h2.indexOf('http') === 0)) {
        hrefs.push(h2);
      }
    }
  }
  return JSON.stringify(hrefs.slice(0, 30));
})();
''';

          final jsonStr = await _runJs(extractHrefsJs);
          if (jsonStr == null || jsonStr.isEmpty) continue;
          try {
            final decoded = jsonDecode(jsonStr);
            final raw = (decoded as List).map((e) => e.toString()).toList();
            urls = _extractTargetUrls(raw);
            if (urls.isNotEmpty) break;
          } catch (_) {
            continue;
          }
        } catch (_) {
          continue;
        }
      }
      if (urls.isNotEmpty) break;
    }

    if (urls.isEmpty) {
      return const ChordScrapeOutcome(error: 'No search results');
    }

    urls.sort((a, b) => _scoreUrl(b).compareTo(_scoreUrl(a)));

    // Raw string: JS regex `/\s$/` keeps its literal `$`
    const extractContentJs = r'''
(function() {
  function isBlock(el) {
    var tag = el.tagName;
    if (['DIV','P','LI','TR','H1','H2','H3','H4','H5','H6','PRE','SECTION','ARTICLE','BLOCKQUOTE','TABLE','UL','OL','TD'].indexOf(tag) !== -1) return true;
    try {
      var d = window.getComputedStyle(el).display;
      return d === 'block' || d === 'flex' || d === 'grid' || d === 'list-item' || d === 'table' || d === 'table-row';
    } catch (e) {
      return false;
    }
  }
  function isChordSpan(el) {
    var cls = (el.className || '') + ' ' + (el.id || '');
    return /chord/i.test(cls);
  }
  function walk(node, out) {
    if (node.nodeType === 3) {
      out.push(node.nodeValue);
      return;
    }
    if (node.nodeType !== 1) return;
    var tag = node.tagName;
    if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'NOSCRIPT' || tag === 'SVG' || tag === 'IFRAME' || tag === 'HEAD') return;
    if (tag === 'BR') { out.push('\n'); return; }

    var block = isBlock(node);
    if (block) out.push('\n');

    if (isChordSpan(node)) {
      var t = (node.innerText || node.textContent || '').trim();
      if (t) out.push('[' + t + ']');
      if (block) out.push('\n');
      return;
    }

    var prevWasInlineEl = false;
    var prevWasChord = false;
    for (var i = 0; i < node.childNodes.length; i++) {
      var ch = node.childNodes[i];
      var chIsChord = ch.nodeType === 1 && isChordSpan(ch);
      var chIsInlineEl = ch.nodeType === 1 && !isBlock(ch) && ch.tagName !== 'BR';
      if (chIsInlineEl && !chIsChord && prevWasInlineEl && !prevWasChord && out.length > 0) {
        var last = out[out.length - 1];
        if (last && !/\s$/.test(last) && !/^\s/.test(ch.textContent || '')) {
          out.push(' ');
        }
      }
      walk(ch, out);
      if (chIsInlineEl) {
        prevWasInlineEl = true;
        prevWasChord = chIsChord;
      } else if (ch.nodeType === 3 && (ch.nodeValue || '').trim() !== '') {
        prevWasInlineEl = false;
        prevWasChord = false;
      } else if (ch.nodeType === 1 && isBlock(ch)) {
        prevWasInlineEl = false;
        prevWasChord = false;
      }
    }

    if (block) out.push('\n');
  }
  function extractFrom(el) {
    var out = [];
    walk(el, out);
    return out.join('').replace(/\n{3,}/g, '\n\n').trim();
  }

  var best = '';
  var pres = document.querySelectorAll('pre');
  for (var i = 0; i < pres.length; i++) {
    var t = extractFrom(pres[i]);
    if (t.length > best.length) best = t;
  }
  if (best.length < 200) {
    var sels = ['[class*="chord"]', '[class*="tab"]', '[id*="chord"]', '[class*="lyric"]', '[class*="song"]'];
    for (var s = 0; s < sels.length; s++) {
      var els = document.querySelectorAll(sels[s]);
      for (var k = 0; k < els.length; k++) {
        var t2 = extractFrom(els[k]);
        if (t2.length > best.length) best = t2;
      }
    }
  }
  if (best.length < 100 && document.body) {
    best = extractFrom(document.body);
  }
  return best;
})();
''';

    for (var i = 0; i < urls.length && i < 4; i++) {
      final url = urls[i];
      if (_scoreUrl(url) <= -50) continue;
      try {
        await _loadAndWait(url, timeout: const Duration(seconds: 15));
        await Future.delayed(const Duration(milliseconds: 600));
        final text = await _runJs(extractContentJs);
        if (text == null || text.trim().isEmpty) continue;

        final cleaned = SmartPasteConverter.cleanRawText(text);
        final score = SmartPasteConverter.scoreChordSheet(cleaned);
        if (score < 3) continue;

        final converted = SmartPasteConverter.convert(cleaned);
        var finalText = (converted ?? cleaned).trim();
        finalText = SmartPasteConverter.stripMetadata(finalText);
        if (finalText.isEmpty) continue;

        final chords = SmartPasteConverter.extractAllChords(finalText);
        final key = chords.isNotEmpty
            ? SmartPasteConverter.detectKeyFromChords(chords)
            : (initialKey ?? 'C');
        return ChordScrapeOutcome(
          chordProBody: finalText,
          key: key,
          sourceUrl: url,
        );
      } catch (_) {
        continue;
      }
    }

    return const ChordScrapeOutcome(error: 'No valid chord sheet found');
  }
}
