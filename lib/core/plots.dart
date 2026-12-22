import 'dart:math';
import 'forms.dart';
import 'meta.dart';
import 'project.dart';

String xml(String s) => s
    .replaceAll('&', '&amp;').replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;').replaceAll('"', '&quot;');
String _t(double x, double y, String s, {String a = 'start', bool b = false, double size = 13}) =>
    '<text x="${x.toStringAsFixed(1)}" y="${y.toStringAsFixed(1)}" font-family="Arial" font-size="$size" '
    'text-anchor="$a"${b ? ' font-weight="bold"' : ''} fill="#111111">${xml(s)}</text>';
String _l(double x1, double y1, double x2, double y2, {bool dash = false}) =>
    '<path d="M${x1.toStringAsFixed(1)} ${y1.toStringAsFixed(1)} L${x2.toStringAsFixed(1)} ${y2.toStringAsFixed(1)}" '
    'stroke="#333333" fill="none"${dash ? ' stroke-dasharray="4 4"' : ''}/>';
String _svg(double w, double h, String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">'
    '<rect width="$w" height="$h" fill="#ffffff"/>$body</svg>';

/// About five round axis ticks covering lo to hi.
List<double> ticks(double lo, double hi) {
  final raw = (hi - lo) / 4;
  if (raw <= 0) return [lo];
  final m = pow(10, (log(raw) / ln10).floor()).toDouble();
  final step = [1, 2, 5, 10].map((x) => x * m).firstWhere((x) => x >= raw);
  return [for (var i = (lo / step).ceil(); i * step <= hi + 1e-12; i++) i * step];
}

/// Round numbers for an effect axis, with where each one goes.
List<(double, String)> _marks(Outcome o, double left, double right) => o.ratio
      ? [
          for (final v in [.001, .002, .005, .01, .02, .05, .1, .2, .5, .8, 1, 1.25, 2, 5, 10, 20, 50, 100, 200, 500, 1000])
            if (log(v) >= left && log(v) <= right) (log(v), '$v')
        ]
      : o.measure == 'PLO'
          ? [
              for (final v in [.001, .005, .01, .05, .1, .2, .3, .5, .7, .8, .9, .95, .99])
                if (log(v / (1 - v)) >= left && log(v / (1 - v)) <= right) (log(v / (1 - v)), '$v')
            ]
          : [for (final v in ticks(left, right)) (v, v.toStringAsFixed((right - left) < .5 ? 3 : (right - left) < 5 ? 1 : 0))];

/// Everything about a plot that can be changed. Kept as text so it can be
/// shared with the review; blanks use the defaults.
class PlotStyle {
  final Map<String, String> v;
  const PlotStyle([this.v = const {}]);
  String text(String k, String or) => v[k]?.isNotEmpty ?? false ? v[k]! : or;
  bool on(String k, [bool or = true]) => v[k] == null ? or : v[k] == 'yes';
  double? number(String k) => double.tryParse(v[k] ?? '');
  String colour(String k, String or) =>
      RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v[k] ?? '') ? v[k]! : or;
  double get size => (number('size') ?? 13).clamp(9, 24);
  int decimals(Outcome o) => (int.tryParse(v['decimals'] ?? '') ?? (o.measure == 'PLO' || o.measure == 'RD' ? 3 : 2)).clamp(0, 4);
}

const plotColours = {
  'Teal': '#0E6B61', 'Black': '#111111', 'Grey': '#666666', 'Blue': '#1F5FA8',
  'Red': '#B3261E', 'Green': '#1B7F4B', 'Orange': '#B85C00', 'Purple': '#6B3FA0',
};

/// Converts a number typed on the display scale to the analysis scale.
double? _scale(Outcome o, double? x) {
  if (x == null) return null;
  if (o.ratio) return x > 0 ? log(x) : null;
  if (o.measure == 'PLO') return x > 0 && x < 1 ? log(x / (1 - x)) : null;
  return x;
}

String forestSvg(Analysis a, [PlotStyle st = const PlotStyle()]) {
  final o = a.o, r = a.pooled;
  if (r == null) return _svg(400, 40, _t(10, 25, 'No data'));
  final weight = {for (var i = 0; i < a.effects.length; i++) a.effects[i].id: r.weights[i]};
  final es = [...a.effects];
  int year(Effect e) => int.tryParse(RegExp(r'\d{4}').allMatches(e.label).lastOrNull?[0] ?? '') ?? 0;
  switch (st.text('order', 'entered')) {
    case 'name': es.sort((x, y) => x.label.toLowerCase().compareTo(y.label.toLowerCase()));
    case 'year': es.sort((x, y) => year(x).compareTo(year(y)));
    case 'effect': es.sort((x, y) => x.y.compareTo(y.y));
    case 'weight': es.sort((x, y) => weight[y.id]!.compareTo(weight[x.id]!));
  }
  final fs = st.size, k = fs / 13, small = fs - 1, row_ = 24 * k, dp = st.decimals(o);
  final c1 = st.colour('colour', '#0E6B61'), c2 = st.colour('pooledColour', '#B3261E');
  final b = StringBuffer();
  String t(double x, double y, String s, {String a = 'start', bool b = false, double? size}) =>
      _t(x, y, s, a: a, b: b, size: size ?? fs);
  String est(double y, double lo, double hi) =>
      '${fmt(shown(o, y), dp)} (${fmt(shown(o, lo), dp)} to ${fmt(shown(o, hi), dp)})';

  // Raw numbers beside each study, as in RevMan.
  final raw = !st.on('counts', false) ? const <String>[] : switch (o.measure) {
    'RR' || 'OR' || 'RD' => ['e1/n1', 'e2/n2'],
    'MD' || 'SMD' => ['m1 (s1)', 'm2 (s2)'],
    'PLO' => ['e1/n1'],
    _ => const <String>[],
  };
  String cell(Effect e, String f) => f.replaceAllMapped(RegExp('[a-z][12]'), (m) {
        final v = e.raw[m[0]!]!;
        return v == v.roundToDouble() ? '${v.round()}' : '$v';
      });
  final rawW = 105 * k;
  final left0 = 260 * k + raw.length * rawW, x0 = left0, x1 = x0 + 330 * k, xe = x1 + 20 * k;
  final weights = st.on('weights');
  final w = xe + (weights ? 290 : 215) * k;
  final null_ = o.measure == 'PLO' ? null : 0.0;
  double lo(Effect e) => e.y - z975 * sqrt(e.v);
  double hi(Effect e) => e.y + z975 * sqrt(e.v);
  // Very wide intervals are clipped with an arrow so other studies stay readable.
  final all = [for (final e in es) ...[lo(e), hi(e)], r.lo, r.hi];
  final mid = [for (final e in es) e.y, r.lo, r.hi, ?null_];
  final spread = max(mid.reduce(max) - mid.reduce(min), .5);
  var left = max(all.reduce(min), mid.reduce(min) - spread), right = min(all.reduce(max), mid.reduce(max) + spread);
  if (null_ != null) (left, right) = (min(left, null_), max(right, null_));
  left = _scale(o, st.number('min')) ?? left;
  right = _scale(o, st.number('max')) ?? right;
  if (left >= right) (left, right) = (all.reduce(min) - .1, all.reduce(max) + .1);
  double x(double v) => x0 + (v.clamp(left, right) - left) / (right - left) * (x1 - x0);

  var y = 24 * k;
  if (st.text('title', '').isNotEmpty) {
    b.write(t(w / 2, y, st.text('title', ''), a: 'middle', b: true, size: fs + 3));
    y += 30 * k;
  }
  b.write(t(10, y, st.text('studyHeading', 'Study'), b: true));
  final names = [st.text('groupA', o.measure == 'PLO' ? 'Events/total' : 'Intervention'), st.text('groupB', 'Comparator')];
  for (var i = 0; i < raw.length; i++) {
    b.write(t(260 * k + i * rawW + rawW / 2 - 5, y, names[i], a: 'middle', b: true));
  }
  b.write(t(xe, y, st.text('effectHeading', '${const {'GENR': 'Ratio', 'GEND': 'Difference', 'PLO': 'Proportion', 'SMD': 'SMD'}[o.measure] ?? measureNames[o.measure]} (95% CI)'), b: true));
  if (weights) b.write(t(w - 10, y, 'Weight', a: 'end', b: true));
  y += 26 * k;
  final top = y - 14 * k;
  void row(Effect e) {
    b.write(t(10, y + 4, e.label.length > 36 ? '${e.label.substring(0, 35)}…' : e.label));
    for (var i = 0; i < raw.length; i++) {
      b.write(t(260 * k + i * rawW + rawW / 2 - 5, y + 4, cell(e, raw[i]), a: 'middle'));
    }
    if (hi(e) >= left && lo(e) <= right) b.write(_l(x(lo(e)), y, x(hi(e)), y));
    if (lo(e) < left) b.write('<path d="M$x0 $y l6 -4 l0 8 Z" fill="#333333"/>');
    if (hi(e) > right) b.write('<path d="M$x1 $y l-6 -4 l0 8 Z" fill="#333333"/>');
    final s = (4 + sqrt(weight[e.id]!) * 1.1) * k * ((st.number('marker') ?? 100).clamp(30, 250) / 100);
    if (e.y >= left && e.y <= right) {
      b.write('<rect x="${(x(e.y) - s / 2).toStringAsFixed(1)}" y="${(y - s / 2).toStringAsFixed(1)}" '
          'width="${s.toStringAsFixed(1)}" height="${s.toStringAsFixed(1)}" fill="$c1"/>');
    }
    b.write(t(xe, y + 4, est(e.y, lo(e), hi(e))));
    if (weights) b.write(t(w - 10, y + 4, '${fmt(weight[e.id]!, 1)}%', a: 'end'));
    y += row_;
  }

  void diamond(Pooled g, String label) {
    b.write(t(10, y + 4, label, b: true));
    b.write('<path d="M${x(g.lo).toStringAsFixed(1)} $y L${x(g.y).toStringAsFixed(1)} ${y - 7 * k} '
        'L${x(g.hi).toStringAsFixed(1)} $y L${x(g.y).toStringAsFixed(1)} ${y + 7 * k} Z" fill="$c2"/>');
    b.write(t(xe, y + 4, est(g.y, g.lo, g.hi), b: true));
    y += row_;
  }

  if (a.groups.length > 1) {
    a.groups.forEach((g, pooled) {
      b.write(t(10, y + 4, g, b: true));
      y += row_;
      es.where((e) => e.group == g).forEach(row);
      diamond(pooled, 'Subtotal (I² ${fmt(pooled.i2, 0)}%)');
    });
  } else {
    es.forEach(row);
  }
  if (st.on('overall')) diamond(r, st.text('overallLabel', 'Overall'));
  if (r.piLo != null && st.on('interval')) {
    b.write(t(10, y + 4, '95% prediction interval'));
    b.write('<path d="M${x(r.piLo!).toStringAsFixed(1)} $y L${x(r.piHi!).toStringAsFixed(1)} $y" stroke="$c2" stroke-width="3"/>');
    b.write(t(xe, y + 4, '${fmt(shown(o, r.piLo!), dp)} to ${fmt(shown(o, r.piHi!), dp)}'));
    y += row_;
  }
  final bottom = y - 8 * k;
  if (null_ != null && null_ >= left && null_ <= right) b.write(_l(x(null_), top, x(null_), bottom));
  if (st.on('overall') && st.on('pooledLine') && r.y >= left && r.y <= right) b.write(_l(x(r.y), top, x(r.y), bottom, dash: true));
  b.write(_l(x0, bottom, x1, bottom));
  final marks = _marks(o, left, right);
  // The no-effect mark is kept; others give way when space is short.
  final used = <double>[];
  for (final (v, s) in [...marks.where((m) => m.$1 == 0), ...marks.where((m) => m.$1 != 0)]) {
    final at = x(v);
    if (used.any((u) => (u - at).abs() < 34 * k)) continue;
    used.add(at);
    b.write(_l(at, bottom, at, bottom + 5));
    b.write(t(at, bottom + 20 * k, s, a: 'middle', size: small));
  }
  y = bottom + 40 * k;
  if (null_ != null && st.on('favours')) {
    final (l, rr) = o.lowerIsBetter ? ('Favours intervention', 'Favours comparator') : ('Favours comparator', 'Favours intervention');
    b.write(t(x(null_) - 8, y, st.text('leftText', l), a: 'end', size: small));
    b.write(t(x(null_) + 8, y, st.text('rightText', rr), size: small));
    y += 22 * k;
  }
  if (st.on('stats')) {
    b.write(t(10, y, 'Heterogeneity: Q = ${fmt(r.q)}, df = ${r.k - 1}, p ${r.pQ < .001 ? '' : '= '}${fmtP(r.pQ)}; '
        'I² = ${fmt(r.i2, 1)}%; tau² = ${fmt(r.tau2, 4)}.', size: small));
    y += 18 * k;
    final sub = subgroupTest(a.groups.values.toList());
    if (sub != null) {
      b.write(t(10, y, 'Test for subgroup differences: Q = ${fmt(sub.q)}, df = ${a.groups.length - 1}, p ${sub.p < .001 ? '' : '= '}${fmtP(sub.p)}.', size: small));
      y += 18 * k;
    }
    b.write(t(10, y, modelText(o), size: small));
    y += 18 * k;
  }
  return _svg(w, y, '$b');
}

String modelText(Outcome o) => switch (o.model) {
      'MH' when const {'RR', 'OR', 'RD'}.contains(o.measure) => 'Fixed effect, Mantel-Haenszel.',
      'FE' || 'MH' => 'Fixed effect, inverse variance.',
      _ => 'Random effects, ${o.model == 'DL' ? 'DerSimonian-Laird' : 'REML'}'
          '${o.hk ? ', Hartung-Knapp confidence interval' : ''}.',
    };

String funnelSvg(Analysis a, [PlotStyle st = const PlotStyle()]) {
  final r = a.pooled, es = a.effects, o = a.o;
  if (r == null) return _svg(400, 40, _t(10, 25, 'No data'));
  // Unique, because a report puts several plots in one page.
  final clip = 'area-${o.id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}-${st.size.round()}';
  final fs = st.size, k = fs / 13;
  final title = st.text('funnelTitle', '');
  final x0 = 70.0 * k, x1 = 570.0 * k, y0 = title.isEmpty ? 20.0 * k : 50.0 * k, y1 = y0 + 340 * k;
  final centre = pool(es, model: 'FE')!.y;
  final seMax = es.map((e) => sqrt(e.v)).reduce(max) * 1.1;
  final contour = st.on('contours', false) && o.measure != 'PLO';
  final half = max(z975 * seMax, es.map((e) => (e.y - centre).abs()).reduce(max)) * 1.05;
  var left = _scale(o, st.number('funnelMin')) ?? centre - half, right = _scale(o, st.number('funnelMax')) ?? centre + half;
  if (left >= right) (left, right) = (centre - half, centre + half);
  double x(double v) => x0 + (v - left) / (right - left) * (x1 - x0);
  double y(double se) => y0 + se / seMax * (y1 - y0);
  final b = StringBuffer();
  if (title.isNotEmpty) b.write(_t((x0 + x1) / 2, 28 * k, title, a: 'middle', b: true, size: fs + 3));
  b.write('<defs><clipPath id="$clip"><rect x="$x0" y="$y0" width="${x1 - x0}" height="${y1 - y0}"/></clipPath></defs><g clip-path="url(#$clip)">');
  if (contour) {
    // Shaded by significance around no effect: p above 0.1, 0.05 to 0.1, 0.01 to 0.05.
    b.write('<rect x="$x0" y="$y0" width="${x1 - x0}" height="${y1 - y0}" fill="#EFEFEF"/>');
    for (final (z, c) in [(2.575829, '#D5D5D5'), (1.959964, '#B9B9B9'), (1.644854, '#FFFFFF')]) {
      b.write('<path d="M${x(0)} $y0 L${x(-z * seMax)} $y1 L${x(z * seMax)} $y1 Z" fill="$c"/>');
    }
  }
  if (st.on('limits')) {
    for (final e in [-z975 * seMax, z975 * seMax]) {
      b.write(_l(x(centre), y0, x(centre + e), y1, dash: true));
    }
  }
  if (st.on('centre')) b.write(_l(x(centre), y0, x(centre), y1, dash: true));
  final c = st.colour('colour', '#0E6B61'), rad = 4.5 * k * ((st.number('marker') ?? 100).clamp(30, 250) / 100);
  for (final e in es) {
    b.write('<circle cx="${x(e.y).toStringAsFixed(1)}" cy="${y(sqrt(e.v)).toStringAsFixed(1)}" r="${rad.toStringAsFixed(1)}" fill="$c" fill-opacity="0.8"/>');
    if (st.on('names', false)) b.write(_t(x(e.y) + rad + 3, y(sqrt(e.v)) + 4, e.label, size: fs - 3));
  }
  b.write('</g>${_l(x0, y1, x1, y1)}${_l(x0, y0, x0, y1)}');
  final used = <double>[];
  for (final (v, s) in _marks(o, left, right)) {
    if (used.any((u) => (u - x(v)).abs() < 34 * k)) continue;
    used.add(x(v));
    b.write('${_l(x(v), y1, x(v), y1 + 5)}${_t(x(v), y1 + 20 * k, s, a: 'middle', size: fs - 1)}');
  }
  for (final s in ticks(0, seMax)) {
    b.write(_t(x0 - 8, y(s) + 4, fmt(s), a: 'end', size: fs - 1));
  }
  b.write(_t((x0 + x1) / 2, y1 + 44 * k, st.text('funnelX', measureNames[o.measure]!.split(' (').first), a: 'middle', size: fs));
  b.write('<g transform="translate(${20 * k} ${(y0 + y1) / 2}) rotate(-90)">${_t(0, 0, 'Standard error', a: 'middle', size: fs)}</g>');
  var h = y1 + 60 * k;
  if (contour) {
    b.write(_t(x0, h, 'White: p > 0.10. Dark grey: 0.05 to 0.10. Mid grey: 0.01 to 0.05. Light grey: p < 0.01.', size: fs - 2));
    h += 20 * k;
  }
  return _svg(600 * k, h, '$b');
}

/// Traffic-light table of the agreed risk of bias judgements for one tool.
String robSvg(Project p, String tool) {
  final t = robTools[tool]!;
  final rows = [for (final id in p.includedStudies) if (p.agreed(id, 'robtool') == tool) id];
  if (rows.isEmpty) return _svg(520, 40, _t(10, 25, 'No agreed ${t.name} assessments yet.'));
  const style = {
    'Low': ('#1B7F4B', '+'), 'Some concerns': ('#C98A00', '?'), 'High': ('#B3261E', '-'),
    'Moderate': ('#C98A00', '?'), 'Serious': ('#C4511A', '-'), 'Critical': ('#7A1210', '!'),
    'No information': ('#666666', 'NI'), 'Unclear': ('#C98A00', '?'),
  };
  final b = StringBuffer();
  for (var d = 0; d < t.domains.length; d++) {
    b.write(_t(300.0 + d * 54, 24, 'D${d + 1}', a: 'middle', b: true));
  }
  var y = 50.0;
  for (final id in rows) {
    b.write(_t(10, y + 4, studyLabel(p, id)));
    for (var d = 0; d < t.domains.length; d++) {
      final v = p.agreed(id, 'r:$tool:$d') ?? '';
      final (c, s) = style[v] ?? ('#666666', v.isEmpty ? '' : v);
      final cx = 300.0 + d * 54;
      b.write('<circle cx="$cx" cy="$y" r="11" fill="${v.isEmpty ? '#ffffff' : c}" stroke="#666666"/>');
      b.write('<text x="$cx" y="${y + 5}" font-family="Arial" font-size="${s.length > 1 ? 10 : 14}" font-weight="bold" text-anchor="middle" fill="#ffffff">$s</text>');
    }
    y += 30;
  }
  y += 6;
  for (final (i, d) in t.domains.indexed) {
    b.write(_t(10, y + 4, 'D${i + 1}: $d', size: 12));
    y += 18;
  }
  if (tool != 'nos') b.write(_t(10, y + 4, 'Symbols: + low, ? some concerns, moderate or unclear, - high or serious, ! critical, NI no information', size: 12));
  return _svg(max(620, 300 + t.domains.length * 54), y + 22, '$b');
}
