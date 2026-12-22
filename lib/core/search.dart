import 'dart:convert';

/// One idea in the question, with every way authors may word it.
class Concept {
  String name;
  List<String> terms, mesh;
  Concept(this.name, this.terms, this.mesh);
  Map<String, dynamic> toJson() => {'name': name, 'terms': terms, 'mesh': mesh};
}

List<Concept> conceptsFrom(String? json) {
  if (json == null || json.isEmpty) return [];
  return [
    for (final c in jsonDecode(json) as List)
      Concept(c['name'] ?? '', List<String>.from(c['terms'] ?? const []),
          List<String>.from(c['mesh'] ?? const []))
  ];
}

const searchDatabases = [
  'PubMed', 'Ovid MEDLINE', 'Embase.com', 'Cochrane CENTRAL', 'Scopus', 'Web of Science',
];

/// Joins words for one idea with OR, and the ideas with AND.
String buildSearch(String db, List<Concept> concepts) {
  String clean(String s) => s.replaceAll(RegExp(r'["\u201C\u201D]'), '').trim();
  final blocks = <String>[];
  for (final c in concepts) {
    final t = [for (final x in c.terms) if (clean(x).isNotEmpty) clean(x)];
    final m = [for (final x in c.mesh) if (clean(x).isNotEmpty) clean(x)];
    if (t.isEmpty && m.isEmpty) continue;
    final or = t.map((x) => '"$x"').join(' OR ');
    // Scopus and Web of Science have no MeSH, so headings are searched as words.
    final words = {...t, ...m}.map((x) => '"$x"').join(' OR ');
    blocks.add(switch (db) {
      'PubMed' => '(${[
          for (final x in m) '"$x"[Mesh]',
          for (final x in t) '"$x"[tiab]',
        ].join(' OR ')})',
      'Ovid MEDLINE' => '(${[
          for (final x in m) 'exp $x/',
          if (t.isNotEmpty) '(${t.join(' or ')}).ti,ab,kf.',
        ].join(' or ')})',
      'Embase.com' => "(${[
          for (final x in m) "'${x.toLowerCase().replaceAll("'", r"\'")}'/exp",
          for (final x in t) "'${x.replaceAll("'", r"\'")}':ti,ab,kw",
        ].join(' OR ')})",
      'Cochrane CENTRAL' => '(${[
          for (final x in m) '[mh "$x"]',
          if (t.isNotEmpty) '($or):ti,ab,kw',
        ].join(' OR ')})',
      'Scopus' => 'TITLE-ABS-KEY($words)',
      _ => 'TS=($words)',
    });
  }
  return blocks.join(db == 'Ovid MEDLINE' ? ' and ' : ' AND ');
}
