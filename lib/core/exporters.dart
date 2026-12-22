import 'models.dart';
import 'project.dart';
import 'stats.dart';

/// Quotes a field, and stops spreadsheets running text as a formula.
String csvField(Object? v) {
  var s = '${v ?? ''}';
  if (RegExp(r'^[=+\-@\t]').hasMatch(s) && num.tryParse(s) == null) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

String toCsv(List<List<Object?>> rows) =>
    '\uFEFF${rows.map((r) => r.map(csvField).join(',')).join('\r\n')}\r\n';

/// Full decision table for the main author. Contains every reviewer's vote.
String decisionsCsv(Project p) {
  final au = p.authors.values.toList();
  final rows = <List<Object?>>[
    [
      'Record ID', 'Title', 'Authors', 'Year', 'Journal', 'DOI', 'PMID',
      'Sources', 'Duplicate of', 'Labels',
      for (final s in [ta, ft]) ...[
        '${stageName[s]}: result',
        '${stageName[s]}: reason',
        '${stageName[s]}: resolved by',
        for (final a in au) ...[
          '${stageName[s]}: ${a.name}',
          '${stageName[s]}: ${a.name} reason/note'
        ],
      ],
      'Not retrieved', 'Main report of study',
    ]
  ];
  for (final r in p.records.values) {
    final dup = p.parent.containsKey(r.id);
    final u = p.unique[r.id] ?? r;
    rows.add([
      r.id, r.title, r.authors, r.year, r.journal, u.doi, u.pmid,
      dup ? r.source : p.sourcesOf(r.id).join('; '),
      dup ? p.root(r.id) : '', (p.labels[r.id] ?? {}).join('; '),
      for (final s in [ta, ft]) ...() {
        final st = p.stages[s]!;
        final here = !dup && (s == ta || p.status(ta, r.id) == Status.include);
        final res = st.resolutions[r.id];
        final stt = here ? p.status(s, r.id) : null;
        return [
          stt?.name ?? '',
          stt == Status.exclude ? p.reasonFor(s, r.id) : '',
          res == null ? '' : p.authors[res.by]?.name ?? '',
          for (final a in au) ...[
            st.decisions[r.id]?[a.id]?.value ?? '',
            [st.decisions[r.id]?[a.id]?.reason ?? '', st.decisions[r.id]?[a.id]?.note ?? '']
                .where((x) => x.isNotEmpty)
                .join(' | '),
          ],
        ];
      }(),
      p.notRetrieved.contains(r.id) ? 'yes' : '',
      p.study[r.id] ?? '',
    ]);
  }
  return toCsv(rows);
}

String toRis(Project p, Iterable<String> ids) {
  final b = StringBuffer();
  for (final id in ids) {
    final r = p.unique[id]!;
    void w(String t, String v) {
      if (v.isNotEmpty) b.write('$t  - $v\r\n');
    }

    b.write('TY  - JOUR\r\n');
    w('TI', r.title);
    for (final a in r.authors.split('; ')) {
      w('AU', a);
    }
    w('PY', r.year);
    w('JO', r.journal);
    w('AB', r.abstract_);
    w('DO', r.doi);
    w('UR', r.url);
    for (final k in r.keywords) {
      w('KW', k);
    }
    b.write('ER  - \r\n\r\n');
  }
  return b.toString();
}

String _x(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// PRISMA 2020 flow diagram as SVG, laid out like the official template.
String prismaSvg(PrismaCounts c) {
  final out = StringBuffer();
  void box(double x, double y, double w, double h, List<String> lines) {
    out.write('<rect x="$x" y="$y" width="$w" height="$h" fill="#ffffff" stroke="#333333"/>');
    var ty = y + 20;
    for (final l in lines) {
      out.write('<text x="${x + 10}" y="$ty" font-family="Arial" font-size="13" fill="#111111">${_x(l)}</text>');
      ty += 18;
    }
  }

  void line(double x1, double y1, double x2, double y2) {
    out.write('<path d="M$x1 $y1 L$x2 $y2" stroke="#333333" fill="none"/>');
    out.write(x1 == x2
        ? '<path d="M${x2 - 5} ${y2 - 8} L$x2 $y2 L${x2 + 5} ${y2 - 8} Z" fill="#333333"/>'
        : '<path d="M${x2 - 8} ${y2 - 5} L$x2 $y2 L${x2 - 8} ${y2 + 5} Z" fill="#333333"/>');
  }

  String cut(String s) => s.length > 40 ? '${s.substring(0, 38)}…' : s;
  List<String> src(String k) => [
        for (final e in c.bySource.entries)
          if (c.kindOf[e.key] == k) '   ${cut(e.key)} (n = ${e.value})'
      ];
  final id = [
    'Records identified from:',
    'Databases (n = ${c.databases})', ...src('database'),
    'Registers (n = ${c.registers})', ...src('register'),
    if (c.other > 0) ...['Other sources (n = ${c.other})', ...src('other')],
  ];
  final reasons = c.excludedFt.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final ex = [
    'Reports excluded (n = ${c.excludedFt.values.fold(0, (a, b) => a + b)}):',
    for (final r in reasons) '   ${cut(r.key)} (n = ${r.value})'
  ];
  double h(List<String> l) => 14.0 + 18 * l.length;
  final h1 = h(id) < 100 ? 100.0 : h(id);
  final y2 = 30 + h1 + 40, y3 = y2 + 90, y4 = y3 + 90;
  final h4 = h(ex) < 50 ? 50.0 : h(ex);
  final y5 = y4 + h4 + 40;
  box(50, 30, 340, h1, id);
  box(450, 30, 340, 100, [
    'Records removed before screening:',
    'Duplicate records removed (n = ${c.duplicates})',
    'Records marked as ineligible by automation',
    '   tools (n = 0)',
  ]);
  line(390, 80, 450, 80);
  line(220, 30 + h1, 220, y2);
  box(50, y2, 340, 50, ['Records screened', '(n = ${c.screened})']);
  box(450, y2, 340, 50, ['Records excluded', '(n = ${c.excludedTa})']);
  line(390, y2 + 25, 450, y2 + 25);
  line(220, y2 + 50, 220, y3);
  box(50, y3, 340, 50, ['Reports sought for retrieval', '(n = ${c.sought})']);
  box(450, y3, 340, 50, ['Reports not retrieved', '(n = ${c.notRetrieved})']);
  line(390, y3 + 25, 450, y3 + 25);
  line(220, y3 + 50, 220, y4);
  box(50, y4, 340, 50, ['Reports assessed for eligibility', '(n = ${c.assessed})']);
  box(450, y4, 340, h4, ex);
  line(390, y4 + 25, 450, y4 + 25);
  line(220, y4 + 50, 220, y5);
  box(50, y5, 340, 68, [
    'Studies included in review (n = ${c.studies})',
    'Reports of included studies (n = ${c.reports})',
    if (!c.finished) 'IN PROGRESS: ${c.pendingTa + c.pendingFt} records undecided',
  ]);
  final total = y5 + 90;
  return '<svg xmlns="http://www.w3.org/2000/svg" width="820" height="$total" viewBox="0 0 820 $total">'
      '<rect width="820" height="$total" fill="#ffffff"/>$out</svg>';
}
