import 'models.dart';
import 'project.dart';

class Agreement {
  final String a, b;
  final int n, agree;
  final double? kappa; // null when it cannot be calculated
  Agreement(this.a, this.b, this.n, this.agree, this.kappa);
  double get percent => n == 0 ? 0 : 100 * agree / n;

  /// Landis and Koch 1977.
  String get label {
    final k = kappa;
    if (k == null) return 'Not calculable';
    if (k < 0) return 'Poor';
    if (k <= .20) return 'Slight';
    if (k <= .40) return 'Fair';
    if (k <= .60) return 'Moderate';
    if (k <= .80) return 'Substantial';
    return 'Almost perfect';
  }
}

/// Cohen's kappa for paired ratings.
double? cohenKappa(List<(String, String)> pairs) {
  if (pairs.isEmpty) return null;
  final n = pairs.length;
  final x = <String, int>{}, y = <String, int>{};
  var same = 0;
  for (final (a, b) in pairs) {
    x[a] = (x[a] ?? 0) + 1;
    y[b] = (y[b] ?? 0) + 1;
    if (a == b) same++;
  }
  final po = same / n;
  var pe = 0.0;
  for (final k in x.keys) {
    pe += x[k]! / n * (y[k] ?? 0) / n;
  }
  return (1 - pe).abs() < 1e-12 ? null : (po - pe) / (1 - pe);
}

/// Agreement for each pair, using only completed votes given before any
/// conflict was resolved. "Maybe" counts as include, as it does in screening.
List<Agreement> agreement(Project p, String stage) {
  final data = <String, List<(String, String)>>{};
  for (final rid in p.pool(stage)) {
    if (!p.complete(stage, rid)) continue;
    final d = p.stages[stage]!.decisions[rid]!;
    final ids = d.keys.toList()..sort();
    String v(String id) =>
        d[id]!.value == 'exclude' ? 'exclude' : 'include';
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        (data['${ids[i]}|${ids[j]}'] ??= []).add((v(ids[i]), v(ids[j])));
      }
    }
  }
  return [
    for (final e in data.entries)
      Agreement(e.key.split('|')[0], e.key.split('|')[1], e.value.length,
          e.value.where((x) => x.$1 == x.$2).length, cohenKappa(e.value))
  ];
}

/// Numbers for the PRISMA 2020 flow diagram, always taken from the records.
class PrismaCounts {
  final bySource = <String, int>{};
  final kindOf = <String, String>{};
  int databases = 0, registers = 0, other = 0, duplicates = 0;
  int screened = 0, excludedTa = 0, sought = 0, notRetrieved = 0;
  int assessed = 0, reports = 0, studies = 0;
  int pendingTa = 0, pendingFt = 0;
  final excludedFt = <String, int>{};
  int get identified => databases + registers + other;
  bool get finished => pendingTa == 0 && pendingFt == 0;

  PrismaCounts(Project p) {
    for (final r in p.records.values) {
      final kind = p.batches[r.batch]?.kind ?? 'database';
      bySource[r.source] = (bySource[r.source] ?? 0) + 1;
      kindOf[r.source] = kind;
      kind == 'database' ? databases++ : kind == 'register' ? registers++ : other++;
    }
    duplicates = p.records.length - p.unique.length;
    screened = p.unique.length;
    for (final id in p.unique.keys) {
      final s = p.status(ta, id);
      if (s == Status.exclude) excludedTa++;
      if (s != Status.exclude && s != Status.include) pendingTa++;
    }
    final main = <String>{};
    for (final id in p.pool(ft)) {
      sought++;
      if (p.notRetrieved.contains(id)) {
        notRetrieved++;
        continue;
      }
      assessed++;
      switch (p.status(ft, id)) {
        case Status.include:
          reports++;
          main.add(p.study[id] ?? id);
        case Status.exclude:
          final r = p.reasonFor(ft, id);
          final k = r.isEmpty ? 'No reason given' : r;
          excludedFt[k] = (excludedFt[k] ?? 0) + 1;
        default:
          pendingFt++;
      }
    }
    studies = main.length;
  }
}
