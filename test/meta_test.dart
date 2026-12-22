import 'package:flutter_test/flutter_test.dart';
import 'package:viruvi/core/meta.dart';

/// Expected values were produced by R 4.5.2 with metafor.
const bcg = [[4,123,11,139],[6,306,29,303],[3,231,11,220],[62,13598,248,12867],[33,5069,47,5808],[180,1541,372,1451],[8,2545,10,629],[505,88391,499,88391],[29,7499,45,7277],[17,1716,65,1665],[186,50634,141,27338],[5,2498,3,2341],[27,16913,29,17854]];
const normand = [[55,47,155,75,64,156],[27,7,31,29,4,32],[64,17,75,119,29,71],[66,20,18,137,48,18],[14,8,8,18,11,13],[19,7,57,18,4,52],[52,45,34,41,34,33],[21,16,110,31,27,183],[30,27,60,23,20,52]];
List<Effect> make(String m, List<List<num>> rows, List<String> keys) => [
      for (final (i, r) in rows.indexed)
        () {
          final raw = {for (final (j, k) in keys.indexed) k: r[j].toDouble()};
          final e = effectOf(m, raw, (s) => fail(s))!;
          return Effect('$i', 'S$i', e.$1, e.$2, raw: raw);
        }()
    ];
void check(Pooled r, List<double> want) {
  final got = [r.y, r.se, r.lo, r.hi, r.p, r.tau2, r.q, r.pQ, r.i2];
  for (var i = 0; i < want.length; i++) {
    final tol = want[i].abs() * 2e-5 + 1e-12;
    expect(got[i], closeTo(want[i], tol), reason: 'value $i');
  }
}

void main() {
  const b = ['e1', 'n1', 'e2', 'n2'], c = ['m1', 's1', 'n1', 'm2', 's2', 'n2'];
  test('risk ratio matches metafor', () {
    final e = make('RR', bcg, b);
    check(pool(e, model: 'FE')!, [-0.4302851637, 0.04049875171, -0.5096612584, -0.3509090689, 2.288629307e-26, 0, 152.2330081, 1.996764591e-26, 92.11734685]);
    check(pool(e, model: 'DL')!, [-0.7141172221, 0.1787420895, -1.06444528, -0.3637891641, 6.462924305e-05, 0.3087602629, 152.2330081, 1.996764591e-26, 92.11734685]);
    check(pool(e)!, [-0.7145323484, 0.1797815318, -1.066897676, -0.362167021, 7.054267349e-05, 0.313243326, 152.2330081, 1.996764591e-26, 92.22138607]);
    check(pool(e, hk: true)!, [-0.7145323484, 0.1807917455, -1.108443723, -0.3206209737, 0.001920015085, 0.313243326]);
    final eg = egger(e)!;
    expect(eg.p, closeTo(0.1887069951, 1e-6));
  });
  test('odds ratio and risk difference match metafor', () {
    check(pool(make('OR', bcg, b))!, [-0.7451777718, 0.1860279154, -1.109785786, -0.3805697575, 6.182600079e-05, 0.3377720451, 163.1649152, 1.188772591e-28, 92.07269155]);
    // metafor with threshold=1e-14; its default stops early for tiny tau2.
    check(pool(make('RD', bcg, b))!, [-0.0251732881433, 0.0108281141637, -0.0463960019246, -0.00395057436202, 0.0200822205958, 0.00142140309567, 276.4737127, 4.020805972e-52, 99.9402318614]);
  });
  test('Mantel-Haenszel matches metafor', () {
    check(mantelHaenszel(make('RR', bcg, b), 'RR')!, [-0.4537096047, 0.03933736687]);
    check(mantelHaenszel(make('OR', bcg, b), 'OR')!, [-0.4734109884, 0.0410077784]);
    // Standard error from the Greenland-Robins formula used by RevMan,
    // calculated directly in R. metafor uses Sato's formula (0.00028666).
    check(mantelHaenszel(make('RD', bcg, b), 'RD')!, [-0.003288181833, 0.0002845159218969]);
  });
  test('mean differences match metafor', () {
    check(pool(make('SMD', normand, c))!, [-0.5371082586, 0.3086614916, -1.142073666, 0.06785714838, 0.08183782181, 0.790842921, 123.7292744, 5.622513232e-23, 95.49493711]);
    check(pool(make('MD', normand, c))!, [-15.10602747, 8.946552846, -32.64094884, 2.428893889, 0.09132015569, 684.6461529, 238.9158109, 3.841809285e-47, 98.97127435]);
  });
  test('proportions match metafor', () {
    check(pool(make('PLO', bcg, ['e1', 'n1']))!, [-4.889471702, 0.3441340712, -5.563962088, -4.214981317, 8.167616056e-46, 1.447679998, 1552.66552, 0, 98.88132891]);
  });
  test('distributions match R', () {
    expect(qT(11), closeTo(2.20098516, 1e-7));
    expect(pT(-2.3, 7), closeTo(0.0549910952, 1e-9));
    expect(pChi2(30, 12), closeTo(0.002792429333, 1e-11));
  });
  test('awkward data', () {
    var why = '';
    expect(effectOf('RR', {'e1': 0, 'n1': 10, 'e2': 0, 'n2': 10}, (s) => why = s), null);
    expect(why, isNotEmpty);
    expect(effectOf('RR', {'e1': 12, 'n1': 10, 'e2': 0, 'n2': 10}, (s) => why = s), null);
    expect(effectOf('GENR', {'est': 2, 'lo': 3, 'hi': 4}, (s) => why = s), null);
    expect(effectOf('OR', {'e1': 0, 'n1': 10, 'e2': 3, 'n2': 10}, (s) => fail(s))!.$2.isFinite, true);
    expect(pool([]), null);
    final one = pool([const Effect('a', 'a', .5, .04)], hk: true)!;
    expect(one.lo, closeTo(.5 - 1.959964 * .2, 1e-5));
    final same = pool([const Effect('a', 'a', .5, .04), const Effect('b', 'b', .5, .04)], hk: true)!;
    expect(same.tau2, 0);
    expect(same.p.isNaN, true);
  });
}
