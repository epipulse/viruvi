import 'package:xml/xml.dart';
import 'models.dart';

class ImportResult {
  final String format;
  final List<Rec> records;
  final int skipped; // entries without a title
  ImportResult(this.format, this.records, this.skipped);
  int get missingAbstract => records.where((r) => r.abstract_.isEmpty).length;
}

String _clean(String s) => s
    .replaceAll(RegExp(r'</?(b|i|em|strong|sub|sup|p|br|jats:[a-z]+)\s*/?>',
        caseSensitive: false), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
String _year(String s) => RegExp(r'(1[89]|20)\d\d').firstMatch(s)?.group(0) ?? '';
String _doi(String s) =>
    RegExp(r'10\.\d{4,9}/[^\s"<>]+').firstMatch(s)?.group(0) ?? '';

/// Detects the format from the content, so a wrong file extension is harmless.
ImportResult parseRefs(String text) {
  final t = text.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final head = t.trimLeft();
  late String f;
  late List<Rec> r;
  if (head.startsWith('<')) {
    (f, r) = ('EndNote XML', _endnote(t));
  } else if (RegExp(r'^PMID\s*- ', multiLine: true).hasMatch(t)) {
    (f, r) = ('PubMed NBIB', _nbib(t));
  } else if (RegExp(r'^TY {1,2}- ?', multiLine: true).hasMatch(t)) {
    (f, r) = ('RIS', _ris(t));
  } else if (RegExp(r'^\s*@\w+\s*\{', multiLine: true).hasMatch(t)) {
    (f, r) = ('BibTeX', _bibtex(t));
  } else {
    (f, r) = ('CSV', _csvRefs(t));
  }
  final ok = r.where((x) => x.title.isNotEmpty).toList();
  return ImportResult(f, ok, r.length - ok.length);
}

Rec _fromTags(Map<String, List<String>> m, Map<String, List<String>> want) {
  List<String> all(String k) => [for (final t in want[k]!) ...?m[t]];
  String one(String k) {
    for (final t in want[k]!) {
      final v = m[t];
      if (v != null && v.isNotEmpty && v.first.trim().isNotEmpty) return v.first;
    }
    return '';
  }

  return Rec(
    title: _clean(one('title')),
    abstract_: _clean(one('abstract')),
    authors: _clean(all('authors').join('; ')),
    year: _year(one('year')),
    journal: _clean(one('journal')),
    doi: _doi(all('doi').join(' ')),
    pmid: RegExp(r'\d+').firstMatch(one('pmid'))?.group(0) ?? '',
    url: one('url').trim(),
    keywords: [for (final k in all('kw')) for (final x in k.split(';')) if (x.trim().isNotEmpty) _clean(x)],
  );
}

List<Rec> _ris(String t) {
  final out = <Rec>[];
  var m = <String, List<String>>{};
  String? last;
  for (final line in t.split('\n')) {
    final x = RegExp(r'^([A-Z][A-Z0-9]) {1,2}-(?: (.*))?$').firstMatch(line);
    if (x != null) {
      last = x.group(1)!;
      if (last == 'ER') {
        if (m.isNotEmpty) out.add(_risRec(m));
        m = {};
        last = null;
      } else {
        (m[last] ??= []).add(x.group(2) ?? '');
      }
    } else if (last != null && line.trim().isNotEmpty) {
      m[last]!.last += ' ${line.trim()}';
    }
  }
  if (m.length > 1) out.add(_risRec(m));
  return out;
}

Rec _risRec(Map<String, List<String>> m) => _fromTags(m, const {
      'title': ['TI', 'T1', 'CT'],
      'abstract': ['AB', 'N2'],
      'authors': ['AU', 'A1'],
      'year': ['PY', 'Y1', 'DA'],
      'journal': ['JO', 'JF', 'T2', 'JA', 'J2'],
      'doi': ['DO', 'M3', 'UR', 'L3'],
      'pmid': ['AN_PMID', 'C2', 'PMID'],
      'url': ['UR', 'L2'],
      'kw': ['KW'],
    });

List<Rec> _nbib(String t) {
  final out = <Rec>[];
  var m = <String, List<String>>{};
  String? last;
  void flush() {
    if (m.isEmpty) return;
    final doi = [
      for (final v in [...?m['LID'], ...?m['AID']])
        if (v.contains('[doi]')) v
    ];
    m['DOI'] = doi;
    out.add(_fromTags(m, const {
      'title': ['TI', 'BTI', 'TT'],
      'abstract': ['AB'],
      'authors': ['FAU', 'AU'],
      'year': ['DP'],
      'journal': ['JT', 'TA'],
      'doi': ['DOI'],
      'pmid': ['PMID'],
      'url': ['URL'],
      'kw': ['OT', 'MH'],
    }));
    final r = out.last;
    // FAU and AU repeat the same people; keep full names only.
    r.authors = _clean((m['FAU'] ?? m['AU'] ?? const []).join('; '));
    if (r.pmid.isNotEmpty) r.url = 'https://pubmed.ncbi.nlm.nih.gov/${r.pmid}/';
    m = {};
  }

  for (final line in t.split('\n')) {
    final x = RegExp(r'^([A-Z]{2,4}) *- (.*)$').firstMatch(line);
    if (x != null && line.length > 4 && line[4] == '-') {
      last = x.group(1)!;
      if (last == 'PMID') flush();
      (m[last] ??= []).add(x.group(2)!);
    } else if (last != null && line.startsWith('      ')) {
      m[last]!.last += ' ${line.trim()}';
    }
  }
  flush();
  return out;
}

List<Rec> _bibtex(String t) {
  final out = <Rec>[];
  for (final e in RegExp(r'@(\w+)\s*\{').allMatches(t)) {
    if (const {'comment', 'string', 'preamble'}
        .contains(e.group(1)!.toLowerCase())) {
      continue;
    }
    final m = <String, List<String>>{};
    var i = t.indexOf(',', e.end);
    if (i < 0) break;
    i++;
    while (i < t.length) {
      final f = RegExp(r'\s*,?\s*([\w-]+)\s*=\s*').matchAsPrefix(t, i);
      if (f == null) break;
      i = f.end;
      if (i >= t.length) break;
      final b = StringBuffer();
      if (t[i] == '{' || t[i] == '"') {
        final quote = t[i] == '"';
        var depth = quote ? 0 : 1;
        i++;
        while (i < t.length) {
          final c = t[i];
          if (c == '\\' && i + 1 < t.length) {
            b.write(t[i + 1] == '&' || t[i + 1] == '%' ? t[i + 1] : c + t[i + 1]);
            i += 2;
            continue;
          }
          if (c == '{') depth++;
          if (c == '}') depth--;
          i++;
          if (quote ? (c == '"' && depth == 0) : depth == 0) break;
          if (c != '{' && c != '}') b.write(c);
        }
      } else {
        while (i < t.length && t[i] != ',' && t[i] != '}') {
          b.write(t[i++]);
        }
      }
      (m[f.group(1)!.toLowerCase()] ??= []).add(b.toString());
    }
    if (m['author'] != null) {
      m['author'] = [m['author']!.first.replaceAll(RegExp(r'\s+and\s+'), '; ')];
    }
    if (m['keywords'] != null) {
      m['keywords'] = [m['keywords']!.first.replaceAll(',', ';')];
    }
    out.add(_fromTags(m, const {
      'title': ['title'],
      'abstract': ['abstract'],
      'authors': ['author'],
      'year': ['year', 'date'],
      'journal': ['journal', 'journaltitle', 'booktitle'],
      'doi': ['doi', 'url'],
      'pmid': ['pmid'],
      'url': ['url'],
      'kw': ['keywords'],
    }));
  }
  return out;
}

List<Rec> _endnote(String t) {
  final doc = XmlDocument.parse(t);
  String s(XmlElement e, List<String> path) {
    Iterable<XmlElement> cur = [e];
    for (final p in path) {
      cur = cur.expand((x) => x.findElements(p));
    }
    return cur.isEmpty ? '' : cur.first.innerText;
  }

  return [
    for (final r in doc.findAllElements('record'))
      Rec(
        title: _clean(s(r, ['titles', 'title'])),
        abstract_: _clean(s(r, ['abstract'])),
        authors: r
            .findAllElements('author')
            .map((a) => _clean(a.innerText))
            .where((a) => a.isNotEmpty)
            .join('; '),
        year: _year(s(r, ['dates', 'year'])),
        journal: _clean([
          s(r, ['periodical', 'full-title']),
          s(r, ['titles', 'secondary-title'])
        ].firstWhere((x) => x.isNotEmpty, orElse: () => '')),
        doi: _doi(s(r, ['electronic-resource-num'])),
        url: s(r, ['urls', 'related-urls', 'url']).trim(),
        keywords:
            r.findAllElements('keyword').map((k) => _clean(k.innerText)).toList(),
      )
  ];
}

/// RFC 4180 parser; also accepts tab and semicolon separated files.
List<List<String>> parseCsv(String t, [String? sep]) {
  final firstLine = t.split('\n').first;
  sep ??= ['\t', ';', ','].reduce((a, b) =>
      a.allMatches(firstLine).length > b.allMatches(firstLine).length ? a : b);
  final rows = <List<String>>[];
  var row = <String>[], b = StringBuffer(), q = false;
  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (q) {
      if (c == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        b.write(c);
      }
    } else if (c == '"' && b.isEmpty) {
      q = true;
    } else if (c == sep) {
      row.add(b.toString());
      b = StringBuffer();
    } else if (c == '\n') {
      row.add(b.toString());
      b = StringBuffer();
      if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
      row = [];
    } else {
      b.write(c);
    }
  }
  row.add(b.toString());
  if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
  return rows;
}

const _cols = {
  'title': ['title', 'article title', 'document title', 'ti'],
  'abstract': ['abstract', 'ab', 'abstract note'],
  'authors': ['authors', 'author', 'author full names', 'author names', 'au'],
  'year': ['year', 'publication year', 'pubyear', 'py', 'date'],
  'journal': ['journal', 'source title', 'journal/book', 'publication title', 'source'],
  'doi': ['doi', 'digital object identifier'],
  'pmid': ['pmid', 'pubmed id', 'medline pmid'],
  'url': ['url', 'link', 'article url'],
  'kw': ['keywords', 'author keywords', 'manual tags'],
};

List<Rec> _csvRefs(String t) {
  final rows = parseCsv(t);
  if (rows.length < 2) throw const FormatException('No records were found in this file.');
  final head = rows.first.map((h) => h.trim().toLowerCase()).toList();
  int col(String k) {
    for (final n in _cols[k]!) {
      final i = head.indexOf(n);
      if (i >= 0) return i;
    }
    return -1;
  }

  final ix = {for (final k in _cols.keys) k: col(k)};
  if (ix['title']! < 0) {
    throw const FormatException(
        'This file was not recognised. Export it as RIS, NBIB, BibTeX or EndNote XML, or use a CSV with a "Title" column.');
  }
  return [
    for (final r in rows.skip(1))
      () {
        String g(String k) => ix[k]! >= 0 && ix[k]! < r.length ? r[ix[k]!] : '';
        final a = _clean(g('abstract'));
        return Rec(
          title: _clean(g('title')),
          abstract_: a == '[No abstract available]' ? '' : a,
          authors: _clean(g('authors')),
          year: _year(g('year')),
          journal: _clean(g('journal')),
          doi: _doi(g('doi')),
          pmid: RegExp(r'\d+').firstMatch(g('pmid'))?.group(0) ?? '',
          url: g('url').trim(),
          keywords: [for (final k in g('kw').split(';')) if (k.trim().isNotEmpty) _clean(k)],
        );
      }()
  ];
}
