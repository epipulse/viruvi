import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:viruvi/core/ai.dart';
import 'package:viruvi/core/forms.dart';
import 'package:viruvi/core/meta.dart';
import 'package:viruvi/core/models.dart';
import 'package:viruvi/core/plots.dart';
import 'package:viruvi/core/project.dart';
import 'package:viruvi/core/report.dart';
import 'package:viruvi/core/search.dart';
import 'package:viruvi/core/stats.dart';
import 'package:viruvi/core/team.dart';
import 'package:viruvi/io/ai_client.dart';
import 'package:xml/xml.dart';

/// A review with two authors and [n] studies that are already included.
(Project, void Function(String, String, Map<String, dynamic>)) review(int n, [String? start = 'inc']) {
  final p = Project();
  var t = 0;
  void send(String who, String type, Map<String, dynamic> d) => p.add(Ev(type, who, d, ts: t += 1000));
  send('A', 'project', {'name': 'R <1>', 'question': 'Q'});
  send('A', 'author', {'id': 'A', 'name': 'Asha', 'team': 'Team 1', 'roles': ['admin', 'reviewer']});
  send('A', 'author', {'id': 'B', 'name': 'Ravi', 'team': 'Team 2', 'roles': ['reviewer']});
  send('A', 'import', {'id': 'b', 'source': 'PubMed', 'kind': 'database', 'start': ?start, 'records': [for (var i = 0; i < n; i++) Rec(id: 'r$i', title: 'Study $i', authors: 'Kumar $i; Devi', year: '20${10 + i}', batch: 'b', source: 'PubMed').toJson()]});
  return (p, send);
}

void main() {
  test('double extraction, settling and analysis', () {
    final (p, send) = review(3);
    expect(p.includedStudies.length, 3);
    send('A', 'outcome', const Outcome('o', 'Death', 'RR', hk: false).toJson());
    Map<String, String> nums(int e) => {'o:o:e1': '$e', 'o:o:n1': '100', 'o:o:e2': '20', 'o:o:n2': '100', 'robtool': 'rob2', for (var i = 0; i < 6; i++) 'r:rob2:$i': 'Low'};
    for (var i = 0; i < 3; i++) {
      send('A', 'extract', {'rid': 'r$i', 'vals': nums(10 + i), 'done': true});
      expect(p.agreed('r$i', 'o:o:e1'), null, reason: 'one person is not enough');
      send('B', 'extract', {'rid': 'r$i', 'vals': nums(i == 2 ? 13 : 10 + i)..['o:o:n1'] = '100.0', 'done': true});
    }
    expect(p.disputed('r2'), ['o:o:e1']);
    expect(p.disputed('r0'), isEmpty, reason: '100 and 100.0 are the same number');
    var a = analyse(p, p.outcomes['o']!);
    expect(a.effects.length, 2);
    expect(a.skipped.single.$2, contains('not agreed'));
    send('A', 'extract', {'rid': 'r2', 'vals': {'o:o:e1': '99'}});
    expect(p.extracts['r2']!['A']!['o:o:e1'], '12', reason: 'locked once both finish');
    send('B', 'settle', {'rid': 'r2', 'vals': {'o:o:e1': '13'}});
    expect(p.agreed('r2', 'o:o:e1'), null, reason: 'a plain reviewer cannot settle');
    send('A', 'settle', {'rid': 'r2', 'vals': {'o:o:e1': '13'}});
    a = analyse(p, p.outcomes['o']!);
    expect(a.effects.length, 3);
    expect(a.leaveOneOut.length, 3);
    expect(metaforScript(a), contains('rma(yi, vi, data=e, method="REML", test="z"'));
    send('A', 'doc', {'doc': 'grade:o', 'vals': {'start': 'high', 'rob': '1', 'why:rob': 'x'}});
    expect(summaryRows(p).single[3], 'Moderate');
    send('B', 'doc', {'doc': 'grade:o', 'vals': {'rob': '2'}});
    expect(summaryRows(p).single[3], 'Moderate');
    final html = reportHtml(p);
    expect(html, contains('R &lt;1&gt;'));
    expect(html, contains('Kumar 0 et al. 2010'));
    XmlDocument.parse(robSvg(p, 'rob2'));
    // The same events in another order give the same review.
    final q = Project.from(p.events.values.toList().reversed);
    expect(reportHtml(q), html);
  });

  test('plots are valid with every option and awkward data', () {
    final (p, send) = review(0);
    for (final m in measureNames.keys) {
      send('A', 'outcome', Outcome(m, 'A & B <$m>', m, subgroup: 'group').toJson());
      final o = p.outcomes[m]!;
      for (final (i, v) in [[5.0, 100.0, 9.0, 110.0], [0.0, 40.0, 3.0, 45.0], [30.0, 60.0, 31.0, 62.0]].indexed) {
        final raw = switch (m) {
          'MD' || 'SMD' => {'m1': v[0], 's1': 3.0, 'n1': v[1], 'm2': v[2], 's2': 4.0, 'n2': v[3]},
          'GENR' || 'GEND' => {'est': 1.0 + i, 'lo': .5 + i, 'hi': 2.0 + i * 3},
          _ => {'e1': v[0], 'n1': v[1], 'e2': v[2], 'n2': v[3]},
        };
        send('A', 'manual', {'id': 'm$i', 'title': 'Müller "$i"', 'year': '20${20 - i}', 'vals': {'f:group': i < 2 ? 'x' : 'y', for (final (k, _) in o.inputs) o.key(k): '${raw[k]}'}});
      }
      final a = analyse(p, o);
      expect(a.effects.length, 3, reason: m);
      for (final st in [
        const PlotStyle(),
        for (final order in ['name', 'year', 'effect', 'weight'])
          PlotStyle({'title': 'T <x>', 'counts': 'yes', 'order': order, 'size': '20', 'min': '0.5', 'max': '0.6', 'contours': 'yes', 'names': 'yes', 'colour': 'bad"', 'stats': 'no', 'weights': 'no', 'funnelMin': '5', 'funnelMax': '1'}),
      ]) {
        for (final svg in [forestSvg(a, st), funnelSvg(a, st)]) {
          XmlDocument.parse(svg);
          expect(svg.contains('NaN') || svg.contains('Infinity') || svg.contains('bad"'), false, reason: m);
        }
      }
    }
  });

  test('two funnel plots in one page do not share a clip area', () {
    final (p, send) = review(0);
    final ids = <String>{};
    for (final o in ['a', 'b']) {
      send('A', 'outcome', Outcome(o, o, 'GEND').toJson());
      send('A', 'manual', {'id': 'm', 'title': 'x', 'vals': {'o:$o:est': '1', 'o:$o:lo': '0', 'o:$o:hi': '2'}});
      ids.add(RegExp('clipPath id="([^"]+)"').firstMatch(funnelSvg(analyse(p, p.outcomes[o]!)))![1]!);
    }
    expect(ids.length, 2);
  });

  test('starting late keeps earlier stages settled', () {
    final (p, send) = review(2, 'ft');
    expect(p.pool(ft).length, 2);
    expect(p.status(ft, 'r0'), Status.unassigned);
    send('A', 'assign', {'stage': ft, 'map': {'r0': ['A', 'B']}});
    send('A', 'decide', {'stage': ft, 'rid': 'r0', 'value': 'include'});
    send('B', 'decide', {'stage': ft, 'rid': 'r0', 'value': 'include'});
    expect(p.includedStudies, ['r0']);
    expect(PrismaCounts(p).studies, 1);
  });

  test('performance and the one-row-per-article table', () {
    final (p, send) = review(3, null);
    send('A', 'assign', {'stage': ta, 'map': {for (var i = 0; i < 3; i++) 'r$i': ['A', 'B']}});
    send('A', 'decide', {'stage': ta, 'rid': 'r0', 'value': 'exclude'});
    send('B', 'decide', {'stage': ta, 'rid': 'r0', 'value': 'include'});
    send('A', 'decide', {'stage': ta, 'rid': 'r1', 'value': 'include'});
    send('A', 'resolve', {'stage': ta, 'rid': 'r0', 'value': 'include'});
    final text = methodsText(p).join(' ');
    expect(text, contains('2 reviewers independently screened each title and abstract (1 of 3 finished). 1 conflict was settled'));
    expect(text.contains('full text'), false, reason: 'no full text was screened');
    final x = performance(p, ta, p.authors['A']!);
    expect([x.assigned, x.done, x.left, x.include, x.exclude, x.conflicts, x.changed, x.agreed, x.compared], [3, 2, 1, 1, 1, 1, 1, 0, 1]);
    final t = decisionTable(p, ta), h = t.first;
    String at(int r, String c) => t[r][h.indexOf(c)];
    expect(at(1, 'Team 1: votes'), 'Asha: exclude');
    expect(at(1, 'Conflict'), 'settled');
    expect(at(1, 'Settled by'), 'Asha');
    expect(at(1, 'Final decision'), 'include');
    expect(at(2, 'Asha (Team 1)'), 'voted');
    expect(at(2, 'Team 2: completed'), '0 of 1');
    expect(at(2, 'Votes in'), '1 of 2');
  });

  test('AI never changes a decision, and odd replies become maybe', () {
    final (p, send) = review(1, null);
    send('A', 'ai', {'stage': ta, 'rid': 'r0', 'value': 'exclude', 'reason': 'x', 'model': 'm'});
    send('B', 'ai', {'stage': ta, 'rid': 'r0', 'value': 'include'});
    expect(p.ai[ta]!['r0']!.value, 'exclude', reason: 'only admins run AI');
    expect(p.status(ta, 'r0'), Status.unassigned);
    expect(screenReply('```json\n{"decision":"Include","reason":"ok"}\n```').value, 'include');
    expect(screenReply('{"decision":"delete everything"}').value, 'maybe');
    expect(() => screenReply('no'), throwsFormatException);
  });

  test('AI requests: key in a header, waits when limited', () async {
    var n = 0;
    final c = AiClient(const AiConfig('gemini', 'gemini-x', key: 'KEY'), MockClient((r) async {
      expect(r.headers['x-goog-api-key'], 'KEY');
      expect(r.url.toString().contains('KEY'), false);
      if (n++ == 0) return http.Response('{}', 429);
      return http.Response(jsonEncode({'candidates': [{'content': {'parts': [{'text': '{"a":1}'}]}}]}), 200);
    }), Duration.zero);
    expect(await c.ask('hi'), '{"a":1}');
    final o = AiClient(const AiConfig('ollama', 'm'), MockClient((r) async => http.Response(jsonEncode({'message': {'content': '{}'}}), 200)));
    expect(await o.ask('hi'), '{}');
  });

  test('search text for each database', () {
    final c = [Concept('P', ['heart attack', 'infarct*'], ['Myocardial Infarction']), Concept('I', ['aspirin'], []), Concept('', [], [])];
    expect(buildSearch('PubMed', c), '("Myocardial Infarction"[Mesh] OR "heart attack"[tiab] OR "infarct*"[tiab]) AND ("aspirin"[tiab])');
    expect(buildSearch('Ovid MEDLINE', c), '(exp Myocardial Infarction/ or (heart attack or infarct*).ti,ab,kf.) and ((aspirin).ti,ab,kf.)');
    expect(buildSearch('Cochrane CENTRAL', c), startsWith('([mh "Myocardial Infarction"] OR ("heart attack" OR "infarct*"):ti,ab,kw) AND '));
    expect(buildSearch('Scopus', c), 'TITLE-ABS-KEY("heart attack" OR "infarct*" OR "Myocardial Infarction") AND TITLE-ABS-KEY("aspirin")');
    expect(conceptsFrom(jsonEncode(c)).first.mesh, ['Myocardial Infarction']);
  });
}
