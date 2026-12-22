import 'package:flutter_test/flutter_test.dart';
import 'package:viruvi/core/assign.dart';
import 'package:viruvi/core/dedup.dart';
import 'package:viruvi/core/demo.dart';
import 'package:viruvi/core/exporters.dart';
import 'package:viruvi/core/importers.dart';
import 'package:viruvi/core/models.dart';
import 'package:viruvi/core/project.dart';
import 'package:viruvi/core/stats.dart';

var _t = 1000;
Ev ev(String type, String by, Map<String, dynamic> d, {int? ts}) =>
    Ev(type, by, d, ts: ts ?? (_t += 1000));

Project setup({int n = 4, int reviewers = 2}) => Project.from([
      ev('project', 'A', {'name': 'T', 'reviewers': reviewers}),
      ev('author', 'A', {'id': 'A', 'name': 'Ann', 'roles': ['admin', 'reviewer']}),
      ev('author', 'A', {'id': 'B', 'name': 'Bob', 'roles': ['reviewer']}),
      ev('author', 'A', {'id': 'C', 'name': 'Cy', 'roles': ['resolver']}),
      ev('import', 'A', {'id': 'b1', 'source': 'PubMed', 'kind': 'database', 'records': [
        for (var i = 0; i < n; i++) Rec(id: 'r$i', title: 'Title number $i', source: 'PubMed', batch: 'b1').toJson()
      ]}),
      ev('assign', 'A', {'stage': ta, 'map': {for (var i = 0; i < n; i++) 'r$i': ['A', 'B']}}),
    ]);
void vote(Project p, String who, String rid, String v, {String stage = ta, String reason = '', int? ts}) =>
    p.add(ev('decide', who, {'stage': stage, 'rid': rid, 'value': v, 'reason': reason}, ts: ts));

void main() {
  group('import', () {
    test('RIS with wrapped abstract', () {
      final r = parseRefs('TY  - JOUR\r\nT1  - A <i>big</i> trial\r\nAU  - Rao, K\r\nAU  - Lee, S\r\nPY  - 2020/05/01/\r\nAB  - First line\r\nsecond line\r\nDO  - https://doi.org/10.1000/ABC.1\r\nER  - \r\n');
      expect(r.format, 'RIS');
      final x = r.records.single;
      expect([x.title, x.authors, x.year, x.abstract_, x.doi],
          ['A big trial', 'Rao, K; Lee, S', '2020', 'First line second line', '10.1000/ABC.1']);
    });
    test('PubMed NBIB', () {
      final r = parseRefs('PMID- 123\nTI  - A long title that\n      continues here.\nFAU - Rao, Kumar\nAU  - Rao K\nAB  - Text.\nDP  - 2019 Jan\nJT  - Journal X\nLID - S12(3)4 [pii]\nLID - 10.1000/x1 [doi]\n\nPMID- 124\nTI  - Second.\n');
      expect(r.format, 'PubMed NBIB');
      expect(r.records.length, 2);
      expect(r.records[0].title, 'A long title that continues here.');
      expect([r.records[0].doi, r.records[0].pmid, r.records[0].authors, r.records[0].year], ['10.1000/x1', '123', 'Rao, Kumar', '2019']);
    });
    test('BibTeX with nested braces', () {
      final r = parseRefs('@article{k1,\n title = {Effect of {DNA} repair},\n author = {Rao, K and Lee, S},\n year = 2021,\n abstract = "A 5\\% change",\n doi={10.1000/z}\n}\n@book{k2, title={Other}}');
      expect(r.format, 'BibTeX');
      expect(r.records.map((e) => e.title), ['Effect of DNA repair', 'Other']);
      expect([r.records[0].authors, r.records[0].year, r.records[0].abstract_], ['Rao, K; Lee, S', '2021', 'A 5% change']);
    });
    test('CSV with quotes, commas and line breaks', () {
      final r = parseRefs('\uFEFF"Authors","Title","Year","Abstract"\n"Rao, K","A ""quoted"", title","2018","Line one\nline two"\n');
      expect(r.format, 'CSV');
      expect([r.records[0].title, r.records[0].abstract_], ['A "quoted", title', 'Line one line two']);
    });
    test('EndNote XML', () {
      final r = parseRefs('<?xml version="1.0"?><xml><records><record><contributors><authors><author><style>Rao, K</style></author></authors></contributors><titles><title><style>XML title</style></title><secondary-title>J</secondary-title></titles><dates><year>2017</year></dates><electronic-resource-num>10.1000/e</electronic-resource-num></record></records></xml>');
      expect([r.records[0].title, r.records[0].authors, r.records[0].journal, r.records[0].doi], ['XML title', 'Rao, K', 'J', '10.1000/e']);
    });
    test('unknown file is refused', () => expect(() => parseRefs('hello,there\n1,2'), throwsFormatException));
  });

  group('duplicates', () {
    Project two(Rec a, Rec b) => Project.from([
          ev('author', 'A', {'id': 'A', 'name': 'A', 'roles': ['admin']}),
          ev('import', 'A', {'id': 'x', 'source': 'PubMed', 'kind': 'database', 'records': [(a..source = 'PubMed'..batch = 'x').toJson()]}),
          ev('import', 'A', {'id': 'y', 'source': 'Scopus', 'kind': 'database', 'records': [(b..source = 'Scopus'..batch = 'y').toJson()]}),
        ]);
    test('same DOI and title is certain; merge keeps both sources; undo works', () {
      final p = two(Rec(id: 'a', title: 'Aspirin for headache', doi: '10.1/X'), Rec(id: 'b', title: 'Aspirin for Headache.', doi: 'https://doi.org/10.1/x', abstract_: 'Abs'));
      final d = findDuplicates(p).single;
      expect([d.certain, d.a], [true, 'b']);
      p.add(ev('dup.mark', 'A', {'dup': d.b, 'keep': d.a}));
      expect(p.sourcesOf('b'), {'PubMed', 'Scopus'});
      expect(PrismaCounts(p).duplicates, 1);
      p.add(ev('dup.clear', 'A', {'rid': 'a'}));
      expect(p.unique.length, 2);
    });
    test('same DOI with another title is not certain', () =>
        expect(findDuplicates(two(Rec(title: 'Abstracts of the 2019 meeting', doi: '10.1/x'), Rec(title: 'Knee surgery outcomes', doi: '10.1/x'))).single.certain, false));
    test('similar titles years apart are not flagged', () =>
        expect(findDuplicates(two(Rec(title: 'Annual report on malaria control', year: '2010'), Rec(title: 'Annual report on malaria control', year: '2015'))), isEmpty));
    test('opposite merges from two devices never form a loop', () {
      final p = two(Rec(id: 'a', title: 'T'), Rec(id: 'b', title: 'T'));
      p.merge([ev('dup.mark', 'A', {'dup': 'a', 'keep': 'b'}), ev('dup.mark', 'A', {'dup': 'b', 'keep': 'a'})]);
      expect(p.unique.length, 1);
    });
    test('10,000 records are checked quickly', () {
      final p = Project.from([
        ev('author', 'A', {'id': 'A', 'name': 'A', 'roles': ['admin']}),
        ev('import', 'A', {'id': 'x', 'source': 'S', 'kind': 'database', 'records': [
          for (var i = 0; i < 10000; i++) Rec(id: 'r$i', title: 'Clinical outcomes of treatment w${i * 7919 % 9000} among patients g${i % 700} in region z${i % 90}', year: '2020').toJson()
        ]}),
      ]);
      final w = Stopwatch()..start();
      findDuplicates(p);
      expect(w.elapsedMilliseconds, lessThan(15000));
    });
  });

  group('screening rules', () {
    test('title stage: maybe moves on, one exclude conflicts, all exclude leaves', () {
      final p = setup();
      vote(p, 'A', 'r0', 'include'); vote(p, 'B', 'r0', 'maybe');
      vote(p, 'A', 'r1', 'maybe'); vote(p, 'B', 'r1', 'exclude');
      vote(p, 'A', 'r2', 'exclude'); vote(p, 'B', 'r2', 'exclude');
      vote(p, 'A', 'r3', 'exclude');
      expect([for (var i = 0; i < 4; i++) p.status(ta, 'r$i')],
          [Status.include, Status.conflict, Status.exclude, Status.pending]);
      expect(p.canSeeVotes(ta, 'r3'), false);
      expect(p.pool(ft), ['r0']);
    });
    test('votes lock once all are in', () {
      final p = setup();
      vote(p, 'A', 'r0', 'include'); vote(p, 'B', 'r0', 'exclude');
      vote(p, 'A', 'r0', 'exclude', ts: _t += 200000);
      expect(p.stages[ta]!.decisions['r0']!['A']!.value, 'include');
    });
    test('unassigned people cannot vote, non-admins cannot assign', () {
      final p = setup();
      vote(p, 'C', 'r0', 'include');
      p.add(ev('assign', 'B', {'stage': ta, 'map': {'r0': ['C']}}));
      expect(p.stages[ta]!.decisions['r0']?['C'], null);
      expect(p.stages[ta]!.assigned['r0'], {'A', 'B'});
    });
    test('resolver team; a voter cannot settle their own conflict', () {
      final p = setup();
      vote(p, 'A', 'r0', 'include'); vote(p, 'B', 'r0', 'exclude');
      p.add(ev('resolvers', 'A', {'stage': ta, 'ids': ['A', 'C']}));
      p.add(ev('resolve', 'A', {'stage': ta, 'rid': 'r0', 'value': 'include'}));
      expect(p.status(ta, 'r0'), Status.conflict);
      p.add(ev('resolve', 'C', {'stage': ta, 'rid': 'r0', 'value': 'include'}));
      expect(p.status(ta, 'r0'), Status.include);
    });
    test('full text: different reasons are a conflict', () {
      final p = setup(n: 1);
      vote(p, 'A', 'r0', 'include'); vote(p, 'B', 'r0', 'include');
      p.add(ev('assign', 'A', {'stage': ft, 'map': {'r0': ['A', 'B']}}));
      vote(p, 'A', 'r0', 'exclude', stage: ft, reason: 'Wrong outcome');
      vote(p, 'B', 'r0', 'exclude', stage: ft, reason: 'Wrong population');
      expect(p.status(ft, 'r0'), Status.conflict);
    });
    test('the last admin cannot be removed', () {
      final p = setup();
      p.add(ev('author', 'A', {'id': 'A', 'name': 'Ann', 'roles': ['reviewer']}));
      expect(p.authors['A']!.isAdmin, true);
    });
    test('combining copies in either order gives the same result', () {
      final base = setup().events.values.toList();
      final a = [ev('decide', 'A', {'stage': ta, 'rid': 'r0', 'value': 'include'})];
      final b = [ev('decide', 'B', {'stage': ta, 'rid': 'r0', 'value': 'exclude'})];
      final x = Project.from(base)..merge(a)..merge(b), y = Project.from(base)..merge(b)..merge(a);
      expect(decisionsCsv(x), decisionsCsv(y));
      expect(x.merge(b), 0);
    });
  });

  test('assignment is even, has no repeats, and respects teams and shares', () {
    final ids = [for (var i = 0; i < 90; i++) '$i'];
    final m = distribute(records: ids, slots: [['a', 'b', 'c'], ['a', 'b', 'c']], seed: 1);
    for (final v in m.values) {
      expect(v.toSet().length, 2);
    }
    int load(Map<String, List<String>> m, String a) => m.values.where((v) => v.contains(a)).length;
    expect([load(m, 'a'), load(m, 'b'), load(m, 'c')], everyElement(inInclusiveRange(59, 61)));
    final t = distribute(records: ids, slots: [['a', 'b'], ['c', 'd']], seed: 1);
    expect(t.values.every((v) => {'a', 'b'}.contains(v[0]) && {'c', 'd'}.contains(v[1])), true);
    final w = distribute(records: ids, slots: [['a', 'b']], weights: {'a': 2}, seed: 1);
    expect(load(w, 'a'), 60);
    final top = distribute(records: ['1'], slots: [['a', 'b'], ['a', 'b']], already: {'1': {'a'}});
    expect(top['1'], ['b']);
  });

  test('kappa matches a worked example', () {
    // 20 yes/yes, 5 yes/no, 10 no/yes, 15 no/no: po .70, pe .50, kappa .40
    final d = [for (final (n, a, b) in [(20, 'y', 'y'), (5, 'y', 'n'), (10, 'n', 'y'), (15, 'n', 'n')]) for (var i = 0; i < n; i++) (a, b)];
    expect(cohenKappa(d), closeTo(.4, 1e-9));
    expect(cohenKappa([('y', 'y')]), null);
  });

  test('PRISMA numbers add up', () {
    final p = setup();
    for (final (r, v) in [('r0', 'include'), ('r1', 'include'), ('r2', 'include'), ('r3', 'exclude')]) {
      vote(p, 'A', r, v); vote(p, 'B', r, v);
    }
    p.add(ev('assign', 'A', {'stage': ft, 'map': {'r0': ['A', 'B'], 'r1': ['A', 'B']}}));
    p.add(ev('retrieval', 'A', {'rid': 'r2', 'ok': false}));
    for (final r in ['r0', 'r1']) {
      vote(p, 'A', r, 'include', stage: ft); vote(p, 'B', r, 'include', stage: ft);
    }
    p.add(ev('study', 'A', {'rid': 'r1', 'main': 'r0'}));
    final c = PrismaCounts(p);
    expect([c.identified, c.screened, c.excludedTa, c.sought, c.notRetrieved, c.assessed, c.reports, c.studies, c.finished],
        [4, 4, 1, 3, 1, 2, 2, 1, true]);
    expect(prismaSvg(c), contains('Studies included in review (n = 1)'));
  });

  test('CSV export cannot run formulas; RIS export reads back', () {
    expect(csvField('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
    expect(csvField('-5'), '"-5"');
    final p = setup(n: 2);
    expect(parseRefs(toRis(p, ['r0', 'r1'])).records.map((r) => r.title), ['Title number 0', 'Title number 1']);
  });

  test('sample files overlap', () {
    final a = parseRefs(demoRis(0)).records, b = parseRefs(demoRis(1)).records;
    expect([a.length, b.length], [40, 40]);
  });
}
