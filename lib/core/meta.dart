import 'dart:math';
import 'forms.dart';
import 'project.dart';

// ---- distributions --------------------------------------------------------

double _lgamma(double x) {
  const c = [76.18009172947146, -86.50532032941677, 24.01409824083091,
      -1.231739572450155, 0.1208650973866179e-2, -0.5395239384953e-5];
  var y = x, t = x + 5.5, s = 1.000000000190015;
  t -= (x + .5) * log(t);
  for (final a in c) {
    s += a / ++y;
  }
  return -t + log(2.5066282746310005 * s / x);
}

double _betacf(double a, double b, double x) {
  const tiny = 1e-300;
  var c = 1.0, d = 1 - (a + b) * x / (a + 1);
  d = 1 / (d.abs() < tiny ? tiny : d);
  var h = d;
  for (var m = 1; m <= 500; m++) {
    for (final aa in [
      m * (b - m) * x / ((a + 2 * m - 1) * (a + 2 * m)),
      -(a + m) * (a + b + m) * x / ((a + 2 * m) * (a + 2 * m + 1)),
    ]) {
      d = 1 + aa * d;
      d = 1 / (d.abs() < tiny ? tiny : d);
      c = 1 + aa / c;
      if (c.abs() < tiny) c = tiny;
      h *= d * c;
    }
    if ((d * c - 1).abs() < 1e-14) break;
  }
  return h;
}

double _betai(double a, double b, double x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  final f = exp(_lgamma(a + b) - _lgamma(a) - _lgamma(b) + a * log(x) + b * log(1 - x));
  return x < (a + 1) / (a + b + 2)
      ? f * _betacf(a, b, x) / a
      : 1 - f * _betacf(b, a, 1 - x) / b;
}

/// Two-sided p value for t.
double pT(double t, double df) => _betai(df / 2, .5, df / (df + t * t));

/// Upper tail of chi-squared.
double pChi2(double x, double df) {
  if (x <= 0) return 1;
  final a = df / 2, z = x / 2;
  final f = exp(-z + a * log(z) - _lgamma(a));
  if (z < a + 1) {
    var s = 1 / a, d = s;
    for (var n = 1; n < 2000; n++) {
      d *= z / (a + n);
      s += d;
      if (d.abs() < s.abs() * 1e-15) break;
    }
    return 1 - s * f;
  }
  var b = z + 1 - a, c = 1e300, d = 1 / b, h = d;
  for (var i = 1; i < 2000; i++) {
    final an = -i * (i - a);
    b += 2;
    d = 1 / (an * d + b);
    c = b + an / c;
    h *= d * c;
    if ((d * c - 1).abs() < 1e-15) break;
  }
  return f * h;
}

/// Two-sided normal p value.
double pZ(double z) => pChi2(z * z, 1);

double _solve(double p, double Function(double) twoSided) {
  var lo = 0.0, hi = 1e6;
  for (var i = 0; i < 200; i++) {
    final m = (lo + hi) / 2;
    twoSided(m) > p ? lo = m : hi = m;
  }
  return (lo + hi) / 2;
}

double qT(double df, [double alpha = .05]) => _solve(alpha, (t) => pT(t, df));
final double z975 = _solve(.05, pZ);

// ---- effect sizes ---------------------------------------------------------

class Effect {
  final String id, label, group;
  final double y, v;
  final Map<String, double> raw;
  const Effect(this.id, this.label, this.y, this.v, {this.raw = const {}, this.group = ''});
}

/// Effect size and variance, or the reason it cannot be calculated.
(double, double)? effectOf(String measure, Map<String, double> r, void Function(String) why) {
  double g(String k) => r[k]!;
  (double, double)? no(String s) {
    why(s);
    return null;
  }

  if (measure == 'GENR' || measure == 'GEND') {
    var est = g('est'), lo = g('lo'), hi = g('hi');
    if (!(lo < hi && lo <= est && est <= hi)) return no('the estimate must lie inside its interval');
    if (measure == 'GENR') {
      if (lo <= 0) return no('ratios must be above 0');
      (est, lo, hi) = (log(est), log(lo), log(hi));
    }
    final se = (hi - lo) / (2 * z975);
    return (est, se * se);
  }
  if (measure == 'MD' || measure == 'SMD') {
    final n1 = g('n1'), n2 = g('n2'), s1 = g('s1'), s2 = g('s2');
    if (n1 < 2 || n2 < 2) return no('each group needs at least 2 people');
    if (s1 <= 0 || s2 <= 0) return no('standard deviations must be above 0');
    final d = g('m1') - g('m2');
    if (measure == 'MD') return (d, s1 * s1 / n1 + s2 * s2 / n2);
    final df = n1 + n2 - 2;
    final sp = sqrt(((n1 - 1) * s1 * s1 + (n2 - 1) * s2 * s2) / df);
    final j = exp(_lgamma(df / 2) - .5 * log(df / 2) - _lgamma((df - 1) / 2));
    final h = j * d / sp;
    return (h, 1 / n1 + 1 / n2 + h * h / (2 * (n1 + n2)));
  }
  var a = g('e1'), n1 = g('n1');
  if (n1 <= 0 || a < 0 || a > n1) return no('events must be between 0 and the total');
  if (measure == 'PLO') {
    var b = n1 - a;
    if (a == 0 || b == 0) {
      a += .5;
      b += .5;
    }
    return (log(a / b), 1 / a + 1 / b);
  }
  var c = g('e2'), n2 = g('n2');
  if (n2 <= 0 || c < 0 || c > n2) return no('events must be between 0 and the total');
  var b = n1 - a, d = n2 - c;
  if (measure != 'RD' && ((a == 0 && c == 0) || (b == 0 && d == 0))) {
    return no('no events, or events in everyone, in both groups');
  }
  if (a == 0 || b == 0 || c == 0 || d == 0) {
    a += .5; b += .5; c += .5; d += .5;
    n1 += 1; n2 += 1;
  }
  switch (measure) {
    case 'RR':
      return (log(a / n1) - log(c / n2), 1 / a - 1 / n1 + 1 / c - 1 / n2);
    case 'OR':
      return (log(a * d / (b * c)), 1 / a + 1 / b + 1 / c + 1 / d);
    default:
      final v = a * b / (n1 * n1 * n1) + c * d / (n2 * n2 * n2);
      // The correction is for the variance only; the difference uses true counts.
      return (g('e1') / g('n1') - g('e2') / g('n2'), v);
  }
}

// ---- pooling --------------------------------------------------------------

class Pooled {
  final int k;
  final double y, se, lo, hi, p, tau2, q, pQ, i2;
  final double? piLo, piHi;
  final List<double> weights; // percent
  const Pooled(this.k, this.y, this.se, this.lo, this.hi, this.p, this.tau2,
      this.q, this.pQ, this.i2, this.piLo, this.piHi, this.weights);
}

/// [model]: 'FE' inverse variance, 'DL' or 'REML' random effects.
Pooled? pool(List<Effect> es, {String model = 'REML', bool hk = false}) {
  final k = es.length;
  if (k == 0) return null;
  final y = [for (final e in es) e.y], v = [for (final e in es) e.v];
  (double, double) mean(double t2) {
    var sw = 0.0, s = 0.0;
    for (var i = 0; i < k; i++) {
      final w = 1 / (v[i] + t2);
      sw += w;
      s += w * y[i];
    }
    return (s / sw, sw);
  }

  final (mf, swf) = mean(0);
  var q = 0.0, sw2 = 0.0;
  for (var i = 0; i < k; i++) {
    q += (y[i] - mf) * (y[i] - mf) / v[i];
    sw2 += 1 / (v[i] * v[i]);
  }
  final c = swf - sw2 / swf;
  var t2 = 0.0;
  if (model != 'FE' && k > 1) {
    t2 = max(0, (q - (k - 1)) / c);
    if (model == 'REML') {
      // Maximise the restricted likelihood by golden-section search from a grid.
      double ll(double t) {
        final (m, sw) = mean(t);
        var l = -.5 * log(sw);
        for (var i = 0; i < k; i++) {
          l -= .5 * (log(v[i] + t) + (y[i] - m) * (y[i] - m) / (v[i] + t));
        }
        return l;
      }

      final spread = y.reduce(max) - y.reduce(min);
      final top = max(spread * spread, 1e-12);
      const steps = 400;
      double at(int i) => top * pow(i / steps, 3);
      var best = 0;
      for (var i = 1; i <= steps; i++) {
        if (ll(at(i)) > ll(at(best))) best = i;
      }
      var a = at(max(0, best - 1)), b = at(min(steps, best + 1));
      final g = (sqrt(5) - 1) / 2;
      for (var i = 0; i < 120; i++) {
        final x1 = b - g * (b - a), x2 = a + g * (b - a);
        ll(x1) >= ll(x2) ? b = x2 : a = x1;
      }
      t2 = (a + b) / 2;
      if (ll(0) >= ll(t2)) t2 = 0;
    }
  }
  final (m, sw) = mean(t2);
  var se = sqrt(1 / sw);
  final useT = hk && model != 'FE' && k > 1;
  if (useT) {
    var s = 0.0;
    for (var i = 0; i < k; i++) {
      s += (y[i] - m) * (y[i] - m) / (v[i] + t2);
    }
    se *= sqrt(s / (k - 1));
  }
  final crit = useT ? qT(k - 1.0) : z975;
  final p = se == 0 ? double.nan : useT ? pT(m / se, k - 1.0) : pZ(m / se);
  // Typical within-study variance (Higgins and Thompson).
  final i2 = k < 2 ? 0.0 : model == 'FE' ? max(0.0, (q - (k - 1)) / q) : t2 / (t2 + (k - 1) / c);
  double? half;
  if (model != 'FE' && k > 2) half = qT(k - 2.0) * sqrt(t2 + se * se);
  return Pooled(k, m, se, m - crit * se, m + crit * se, p, t2, q,
      k < 2 ? double.nan : pChi2(q, k - 1.0), 100 * i2,
      half == null ? null : m - half, half == null ? null : m + half,
      [for (var i = 0; i < k; i++) 100 / (v[i] + t2) / sw]);
}

/// Mantel-Haenszel fixed-effect pooling from the original 2x2 counts.
Pooled? mantelHaenszel(List<Effect> es, String measure) {
  final base = pool(es, model: 'FE');
  if (base == null) return null;
  var r = 0.0, s = 0.0, pr = 0.0, psqr = 0.0, qs = 0.0, v = 0.0, w = 0.0;
  final ws = <double>[];
  for (final e in es) {
    final a = e.raw['e1']!, n1 = e.raw['n1']!, c = e.raw['e2']!, n2 = e.raw['n2']!;
    final b = n1 - a, d = n2 - c, n = n1 + n2;
    switch (measure) {
      case 'RR':
        r += a * n2 / n;
        s += c * n1 / n;
        v += (n1 * n2 * (a + c) - a * c * n) / (n * n);
        ws.add(c * n1 / n);
      case 'OR':
        final ri = a * d / n, si = b * c / n, pi = (a + d) / n, qi = (b + c) / n;
        r += ri;
        s += si;
        pr += pi * ri;
        psqr += pi * si + qi * ri;
        qs += qi * si;
        ws.add(si);
      default:
        r += (a * n2 - c * n1) / n;
        w += n1 * n2 / n;
        v += (a * b * n2 * n2 * n2 + c * d * n1 * n1 * n1) / (n1 * n2 * n * n);
        ws.add(n1 * n2 / n);
    }
  }
  if (measure != 'RD' && (r == 0 || s == 0)) return null;
  final (y, vv) = switch (measure) {
    'RR' => (log(r / s), v / (r * s)),
    'OR' => (log(r / s), pr / (2 * r * r) + psqr / (2 * r * s) + qs / (2 * s * s)),
    _ => (r / w, v / (w * w)),
  };
  final se = sqrt(vv), total = ws.fold(0.0, (a, b) => a + b);
  var q = 0.0;
  for (final e in es) {
    q += (e.y - y) * (e.y - y) / e.v;
  }
  final k = es.length;
  return Pooled(k, y, se, y - z975 * se, y + z975 * se, pZ(y / se), 0, q,
      k < 2 ? double.nan : pChi2(q, k - 1.0), k < 2 || q == 0 ? 0 : 100 * max(0.0, (q - (k - 1)) / q),
      null, null, [for (final x in ws) 100 * x / total]);
}

Pooled? poolFor(Outcome o, List<Effect> es) =>
    o.model == 'MH' && const {'RR', 'OR', 'RD'}.contains(o.measure)
        ? mantelHaenszel(es, o.measure)
        : pool(es, model: o.model == 'MH' ? 'FE' : o.model, hk: o.hk);

/// Egger's regression test. Returns the intercept and its p value.
({double intercept, double p})? egger(List<Effect> es) {
  final n = es.length;
  if (n < 3) return null;
  final x = [for (final e in es) 1 / sqrt(e.v)], y = [for (final e in es) e.y / sqrt(e.v)];
  final mx = x.reduce((a, b) => a + b) / n, my = y.reduce((a, b) => a + b) / n;
  var sxx = 0.0, sxy = 0.0;
  for (var i = 0; i < n; i++) {
    sxx += (x[i] - mx) * (x[i] - mx);
    sxy += (x[i] - mx) * (y[i] - my);
  }
  if (sxx < 1e-12) return null;
  final b = sxy / sxx, a = my - b * mx;
  var sse = 0.0;
  for (var i = 0; i < n; i++) {
    final r = y[i] - a - b * x[i];
    sse += r * r;
  }
  final se = sqrt(sse / (n - 2) * (1 / n + mx * mx / sxx));
  return (intercept: a, p: se == 0 ? double.nan : pT(a / se, n - 2.0));
}

/// Test for a difference between subgroups.
({double q, double p})? subgroupTest(List<Pooled> g) {
  if (g.length < 2 || g.any((x) => x.se == 0)) return null;
  var sw = 0.0, s = 0.0;
  for (final x in g) {
    sw += 1 / (x.se * x.se);
    s += x.y / (x.se * x.se);
  }
  var q = 0.0;
  for (final x in g) {
    q += pow(x.y - s / sw, 2) / (x.se * x.se);
  }
  return (q: q, p: pChi2(q, g.length - 1.0));
}

/// Back-transforms for display.
double shown(Outcome o, double y) =>
    o.ratio ? exp(y) : o.measure == 'PLO' ? 1 / (1 + exp(-y)) : y;

String fmt(double x, [int d = 2]) => x.isNaN ? '–' : x.toStringAsFixed(d);
String fmtP(double p) => p.isNaN ? '–' : p < .001 ? '<0.001' : p.toStringAsFixed(3);
String ci(Outcome o, double y, double lo, double hi) {
  final d = o.measure == 'PLO' || o.measure == 'RD' ? 3 : 2;
  return '${fmt(shown(o, y), d)} (${fmt(shown(o, lo), d)} to ${fmt(shown(o, hi), d)})';
}

class Analysis {
  final Outcome o;
  final List<Effect> effects;
  final List<(String, String)> skipped; // study, reason
  final Pooled? pooled;
  final Map<String, Pooled> groups;
  Analysis(this.o, this.effects, this.skipped, this.pooled, this.groups);

  List<(String, Pooled)> get leaveOneOut => effects.length < 3
      ? const []
      : [
          for (final e in effects)
            if (poolFor(o, [for (final x in effects) if (x.id != e.id) x]) case final r?) (e.label, r)
        ];
}

String studyLabel(Project p, String rid) {
  final r = p.rec(rid);
  if (p.manual.containsKey(rid)) return '${r.title} ${r.year}'.trim();
  final first = r.authors.split(RegExp(r'[;,]')).first.trim();
  final many = r.authors.contains(';');
  return first.isEmpty
      ? (r.title.length > 32 ? '${r.title.substring(0, 32)}…' : r.title)
      : '$first${many ? ' et al.' : ''} ${r.year}'.trim();
}

/// Reads agreed extraction values and analyses one outcome.
Analysis analyse(Project p, Outcome o) {
  final es = <Effect>[], skipped = <(String, String)>[];
  for (final rid in p.includedStudies) {
    final label = studyLabel(p, rid), raw = <String, double>{};
    final texts = {for (final (k, _) in o.inputs) k: p.agreed(rid, o.key(k))};
    if (texts.values.every((t) => t == null || t.isEmpty)) {
      skipped.add((label, p.disputed(rid).any((k) => k.startsWith('o:${o.id}:'))
          ? 'extractors disagree' : 'no agreed data'));
      continue;
    }
    texts.forEach((k, t) {
      final n = double.tryParse((t ?? '').replaceAll(',', '').trim());
      if (n != null && n.isFinite) raw[k] = n;
    });
    if (raw.length < o.inputs.length) {
      skipped.add((label, 'numbers missing or not agreed'));
      continue;
    }
    var why = '';
    final e = effectOf(o.measure, raw, (s) => why = s);
    e == null
        ? skipped.add((label, why))
        : es.add(Effect(rid, label, e.$1, e.$2, raw: raw,
            group: o.subgroup.isEmpty ? '' : (p.agreed(rid, 'f:${o.subgroup}') ?? 'Not stated')));
  }
  final groups = <String, Pooled>{};
  if (o.subgroup.isNotEmpty) {
    for (final g in {for (final e in es) e.group}) {
      final r = poolFor(o, [for (final e in es) if (e.group == g) e]);
      if (r != null) groups[g] = r;
    }
  }
  return Analysis(o, es, skipped, poolFor(o, es), groups);
}
