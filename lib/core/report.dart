import 'ai.dart';
import 'forms.dart';
import 'meta.dart';
import 'models.dart';
import 'plots.dart';
import 'exporters.dart';
import 'project.dart';
import 'search.dart';
import 'stats.dart';

/// PRISMA 2020 items in short form (Page 2021, CC BY). Item, topic, what to report.
const prismaItems = [
  ('1', 'Title', 'Identify the report as a systematic review.'),
  ('2', 'Abstract', 'Follow the PRISMA 2020 for Abstracts checklist.'),
  ('3', 'Rationale', 'Why the review is needed, given what is known.'),
  ('4', 'Objectives', 'The objectives or questions addressed.'),
  ('5', 'Eligibility criteria', 'Inclusion and exclusion criteria, and how studies were grouped.'),
  ('6', 'Information sources', 'Every source searched, and the date each was last searched.'),
  ('7', 'Search strategy', 'Full strategies for all sources, with filters and limits.'),
  ('8', 'Selection process', 'How many reviewers screened, whether independently, and any automation.'),
  ('9', 'Data collection process', 'How data were collected, by how many reviewers, and how confirmed.'),
  ('10a', 'Data items: outcomes', 'All outcomes for which data were sought.'),
  ('10b', 'Data items: other variables', 'Other variables sought, and assumptions about missing information.'),
  ('11', 'Risk of bias assessment', 'Tool used, number of reviewers and any automation.'),
  ('12', 'Effect measures', 'The effect measure used for each outcome.'),
  ('13a', 'Synthesis: eligibility', 'How studies were chosen for each synthesis.'),
  ('13b', 'Synthesis: preparation', 'Handling of missing statistics and conversions.'),
  ('13c', 'Synthesis: display', 'How results are tabulated or displayed.'),
  ('13d', 'Synthesis: methods', 'Model, heterogeneity methods and software, with reasons.'),
  ('13e', 'Synthesis: heterogeneity', 'Subgroup analysis or meta-regression.'),
  ('13f', 'Synthesis: sensitivity', 'Sensitivity analyses.'),
  ('14', 'Reporting bias assessment', 'How bias from missing results was assessed.'),
  ('15', 'Certainty assessment', 'How certainty in the evidence was assessed.'),
  ('16a', 'Study selection', 'Results of the search and selection, ideally with a flow diagram.'),
  ('16b', 'Excluded studies', 'Studies that looked eligible but were excluded, with reasons.'),
  ('17', 'Study characteristics', 'Cite each included study and present its characteristics.'),
  ('18', 'Risk of bias in studies', 'Assessments for each included study.'),
  ('19', 'Results of individual studies', 'Summary statistics and effect estimates for each study.'),
  ('20a', 'Syntheses: contributing studies', 'Characteristics and risk of bias of contributing studies.'),
  ('20b', 'Syntheses: results', 'Summary estimates, precision and heterogeneity.'),
  ('20c', 'Syntheses: causes of heterogeneity', 'Results of investigations of heterogeneity.'),
  ('20d', 'Syntheses: sensitivity', 'Results of sensitivity analyses.'),
  ('21', 'Reporting biases', 'Assessment of bias from missing results for each synthesis.'),
  ('22', 'Certainty of evidence', 'Certainty for each outcome.'),
  ('23a', 'Discussion: interpretation', 'Results in the context of other evidence.'),
  ('23b', 'Discussion: evidence limitations', 'Limitations of the included evidence.'),
  ('23c', 'Discussion: process limitations', 'Limitations of the review process.'),
  ('23d', 'Discussion: implications', 'Implications for practice, policy and research.'),
  ('24a', 'Registration', 'Register name and number, or state that it was not registered.'),
  ('24b', 'Protocol', 'Where the protocol can be read.'),
  ('24c', 'Amendments', 'Changes to the registration or protocol.'),
  ('25', 'Support', 'Funding and the role of funders.'),
  ('26', 'Competing interests', 'Competing interests of the authors.'),
  ('27', 'Availability', 'Which data, code and materials are available, and where.'),
];

String protocolText(Project p) {
  final d = p.docs['protocol'] ?? const {};
  return [
    '# ${d['title'] ?? p.name}', '',
    for (final (k, l, _) in protocolFields)
      if (k != 'title') ...['## $l', d[k] ?? '[not written yet]', ''],
  ].join('\n');
}

String extractionCsv(Project p) {
  final cols = [
    for (final f in p.form) ('f:${f.id}', f.label),
    for (final o in p.outcomes.values) for (final (k, l) in o.inputs) (o.key(k), '${o.name}: $l'),
  ];
  return toCsv([
    ['Study ID', 'Study', 'Title', 'DOI', for (final c in cols) c.$2],
    for (final id in p.includedStudies)
      [id, studyLabel(p, id), p.rec(id).title, p.rec(id).doi, for (final c in cols) p.agreed(id, c.$1) ?? ''],
  ]);
}

/// Data for one outcome plus the R code that repeats the analysis.
String metaforScript(Analysis a) {
  final o = a.o, keys = [for (final (k, _) in o.inputs) k];
  String q(String s) => '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', ' ')}"';
  final method = o.model == 'MH' ? 'FE' : o.model, test = o.hk && method != 'FE' ? 'knha' : 'z';
  final data = 'd <- data.frame(\n  study = c(${a.effects.map((e) => q(e.label)).join(', ')}),\n'
      '${keys.map((k) => '  $k = c(${a.effects.map((e) => e.raw[k]).join(', ')})').join(',\n')})';
  final fit = switch (o.measure) {
    'RR' || 'OR' || 'RD' => 'e <- escalc("${o.measure}", ai=e1, n1i=n1, ci=e2, n2i=n2, data=d)',
    'MD' || 'SMD' => 'e <- escalc("${o.measure}", m1i=m1, sd1i=s1, n1i=n1, m2i=m2, sd2i=s2, n2i=n2, data=d)',
    'PLO' => 'e <- escalc("PLO", xi=e1, ni=n1, data=d)',
    'GENR' => 'e <- transform(d, yi=log(est), vi=((log(hi)-log(lo))/(2*qnorm(.975)))^2)',
    _ => 'e <- transform(d, yi=est, vi=((hi-lo)/(2*qnorm(.975)))^2)',
  };
  final run = o.model == 'MH' && const {'RR', 'OR', 'RD'}.contains(o.measure)
      ? 'r <- rma.mh(measure="${o.measure}", ai=e1, n1i=n1, ci=e2, n2i=n2, data=d, slab=study)'
      : 'r <- rma(yi, vi, data=e, method="$method", test="$test", slab=study)';
  return '# ${o.name}: ${measureNames[o.measure]}\nlibrary(metafor)\n$data\n$fit\n$run\nprint(r)\n'
      '${o.ratio ? 'predict(r, transf=exp)\nforest(r, atransf=exp)' : o.measure == 'PLO' ? 'predict(r, transf=transf.ilogit)\nforest(r, atransf=transf.ilogit)' : 'predict(r)\nforest(r)'}\nfunnel(r)\n';
}

String gradeCsv(Project p) => toCsv([
      ['Outcome', 'Studies', 'Effect (95% CI)', 'Certainty', 'Reasons'],
      for (final r in summaryRows(p)) r,
    ]);

List<List<String>> summaryRows(Project p) => [
      for (final o in p.outcomes.values)
        () {
          final a = analyse(p, o), g = p.docs['grade:${o.id}'] ?? const <String, String>{};
          final why = [
            for (final e in {...gradeDown, ...gradeUp}.entries)
              if ((int.tryParse(g[e.key] ?? '') ?? 0) > 0)
                '${e.value} ${gradeUp.containsKey(e.key) ? '+' : '-'}${g[e.key]}${(g['why:${e.key}'] ?? '').isEmpty ? '' : ': ${g['why:${e.key}']}'}'
          ];
          return [
            o.name, '${a.effects.length}',
            a.pooled == null ? 'Not pooled' : '${measureNames[o.measure]!.split(' (').first} ${ci(o, a.pooled!.y, a.pooled!.lo, a.pooled!.hi)}',
            g['start'] == null ? 'Not rated' : certainty(g), why.join('; '),
          ];
        }()
    ];

/// What the votes show about screening at one stage, or null if none is done.
String? _screened(Project p, String stage) {
  final all = p.pool(stage), done = [for (final id in all) if (p.complete(stage, id)) id];
  if (done.isEmpty) return null;
  final votes = [for (final id in done) p.stages[stage]!.decisions[id]?.length ?? 0]..sort();
  final n = votes.first == votes.last ? '${votes.first}' : '${votes.first} to ${votes.last}';
  final item = stage == ta ? 'title and abstract' : 'full text';
  final settled = p.stages[stage]!.resolutions.length;
  return '${n == '1' ? '1 reviewer' : '$n reviewers independently'} screened each $item'
      '${done.length == all.length ? '' : ' (${done.length} of ${all.length} finished)'}.'
      '${settled == 0 ? '' : ' $settled conflict${settled == 1 ? ' was' : 's were'} settled by [describe how, for example discussion or a third reviewer].'}';
}

/// The methods paragraph, written only from what the review recorded.
List<String> methodsText(Project p) {
  final d = p.docs['protocol'] ?? const <String, String>{};
  final searched = [for (final b in p.batches.values) '${b.source} (${b.date.isEmpty ? 'date not recorded' : b.date})'];
  final k = [for (final s in [ta, ft]) for (final a in agreement(p, s)) if (a.kappa != null) '${a.kappa!.toStringAsFixed(2)} (${stageName[s]!.toLowerCase()})'];
  final models = {for (final a in [...p.ai[ta]!.values, ...p.ai[ft]!.values]) a.model};
  return [
    d['registry'] == null ? 'The review was not registered, or the registration has not been recorded.' : 'The review was registered: ${d['registry']}.',
    if (searched.isNotEmpty) 'We searched ${searched.join(', ')}.',
    for (final s in [ta, ft]) ?_screened(p, s),
    if (k.isNotEmpty) 'Cohen\'s kappa was ${k.join(', ')}.',
    if (p.extractDone.isNotEmpty) '${p.extractors == 1 ? 'One reviewer' : '${p.extractors} reviewers independently'} extracted data and assessed risk of bias.',
    if (p.manual.isNotEmpty) 'Data for ${p.manual.length} studies were entered directly for meta-analysis.',
    for (final o in p.outcomes.values) '${o.name}: ${measureNames[o.measure]!.toLowerCase()}. ${modelText(o)}',
    if (models.isNotEmpty)
      'AI suggestions (${models.join(', ')}) were ${p.aiMode == 'before' ? 'shown to reviewers before they voted' : 'shown only when conflicts were settled'}. They were not counted as votes.',
    'The review was managed in Viruvi (Epinava).',
  ];
}

/// A self-contained web page that opens in Word or a browser.
String reportHtml(Project p) {
  final b = StringBuffer();
  void h(String s) => b.write('<h2>${xml(s)}</h2>');
  void para(String s) => b.write('<p>${xml(s).replaceAll('\n', '<br>')}</p>');
  void table(List<List<String>> rows) {
    b.write('<table><tr>${rows.first.map((c) => '<th>${xml(c)}</th>').join()}</tr>');
    for (final r in rows.skip(1)) {
      b.write('<tr>${r.map((c) => '<td>${xml(c)}</td>').join()}</tr>');
    }
    b.write('</table>');
  }

  final d = p.docs['protocol'] ?? const <String, String>{}, counts = PrismaCounts(p);
  b.write('<h1>${xml(d['title'] ?? p.name)}</h1>');
  if (!counts.finished) para('DRAFT: screening is not finished.');
  h('Question and criteria');
  para(p.question.isEmpty ? '[No question entered]' : p.question);
  para(p.criteria.isEmpty ? '[No criteria entered]' : p.criteria);
  h('Methods');
  methodsText(p).forEach(para);
  final searches = [for (final x in p.batches.values) if (x.query.isNotEmpty) [x.source, x.date, '${x.count}', x.query]];
  if (searches.isNotEmpty) {
    h('Search strategies');
    table([['Source', 'Date', 'Records', 'Search'], ...searches]);
  } else {
    final c = conceptsFrom(p.docs['search']?['concepts']);
    if (c.isNotEmpty) {
      h('Planned search');
      table([['Database', 'Search'], for (final x in searchDatabases) [x, buildSearch(x, c)]]);
    }
  }
  if (p.records.isNotEmpty) {
    h('Study selection');
    if (p.startedLate) para('Some studies were screened outside Viruvi, so this diagram does not show the whole selection.');
    b.write(prismaSvg(counts));
    final ex = [
      for (final id in p.pool(ft))
        if (p.status(ft, id) == Status.exclude) [studyLabel(p, id), p.unique[id]!.title, p.reasonFor(ft, id)]
    ];
    if (ex.isNotEmpty) {
      h('Reports excluded at full text');
      table([['Report', 'Title', 'Reason'], ...ex]);
    }
  }
  final inc = p.includedStudies;
  if (inc.isNotEmpty) {
    h('Included studies');
    final cols = [for (final f in p.form) if (inc.any((i) => p.agreed(i, 'f:${f.id}') != null)) f];
    table([
      ['Study', 'Title', for (final f in cols) f.label],
      for (final i in inc) [studyLabel(p, i), p.rec(i).title, for (final f in cols) p.agreed(i, 'f:${f.id}') ?? ''],
    ]);
  }
  final tools = {for (final i in inc) p.agreed(i, 'robtool')}.whereType<String>().where(robTools.containsKey);
  if (tools.isNotEmpty) {
    h('Risk of bias');
    for (final t in tools) {
      b.write('<h3>${xml(robTools[t]!.name)}</h3>${robSvg(p, t)}');
    }
  }
  if (p.outcomes.isNotEmpty) h('Results of syntheses');
  for (final o in p.outcomes.values) {
    final a = analyse(p, o), st = PlotStyle(p.docs['plot:${o.id}'] ?? const {});
    b.write('<h3>${xml(o.name)}</h3>');
    if (a.pooled == null) {
      para('No agreed data to pool.');
    } else {
      b.write(forestSvg(a, st));
      if (a.effects.length >= 10) b.write('<br>${funnelSvg(a, st)}');
    }
    if (a.skipped.isNotEmpty) para('Not in this analysis: ${a.skipped.map((s) => '${s.$1} (${s.$2})').join('; ')}.');
  }
  if (p.outcomes.isNotEmpty) {
    h('Summary of findings (GRADE)');
    table([['Outcome', 'Studies', 'Effect (95% CI)', 'Certainty', 'Reasons'], ...summaryRows(p)]);
  }
  final ai = [for (final s in [ta, ft]) if (aiAccuracy(p, s) case final x when x.n > 0) [stageName[s]!, '${x.n}', '${x.tp}', '${x.fn}', '${x.tn}', '${x.fp}']];
  if (ai.isNotEmpty) {
    h('AI suggestions compared with final decisions');
    table([['Stage', 'Articles', 'Both include', 'AI excluded, team included', 'Both exclude', 'AI included, team excluded'], ...ai]);
  }
  final c = p.docs['prisma'] ?? const <String, String>{};
  h('PRISMA 2020 checklist');
  table([['Item', 'Topic', 'What to report', 'Where it is reported'], for (final (n, t, w) in prismaItems) [n, t, w, c[n] ?? '']]);
  return '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>${xml(p.name)}</title><style>'
      'body{font-family:Arial,sans-serif;max-width:1000px;margin:32px auto;padding:0 16px;line-height:1.5;color:#111}'
      'table{border-collapse:collapse;width:100%;font-size:13px}th,td{border:1px solid #888;padding:6px;text-align:left;vertical-align:top}'
      'svg{max-width:100%;height:auto}</style></head><body>$b</body></html>';
}
