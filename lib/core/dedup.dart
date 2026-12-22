import 'models.dart';
import 'project.dart';

class DupPair {
  final String a, b, why;
  final double score;
  final bool certain;
  DupPair(this.a, this.b, this.score, this.why, this.certain);
}

String normDoi(String s) => s
    .trim()
    .toLowerCase()
    .replaceFirst(RegExp(r'^(https?://(dx\.)?doi\.org/|doi:\s*)'), '')
    .replaceFirst(RegExp(r'[\s.]+$'), '');

String normTitle(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

double titleSimilarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  Map<String, int> grams(String s) {
    final m = <String, int>{};
    for (var i = 0; i < s.length - 1; i++) {
      final g = s.substring(i, i + 2);
      m[g] = (m[g] ?? 0) + 1;
    }
    return m;
  }

  final x = grams(a), y = grams(b);
  var hit = 0;
  x.forEach((k, v) {
    final w = y[k];
    if (w != null) hit += v < w ? v : w;
  });
  final total = a.length + b.length - 2;
  return total <= 0 ? 0 : 2 * hit / total;
}

/// Suggests duplicate pairs among kept records. Nothing is merged here.
List<DupPair> findDuplicates(Project p) {
  final recs = p.unique.values.toList();
  final title = {for (final r in recs) r.id: normTitle(r.title)};
  final found = <String, DupPair>{};

  // Richer record is kept: abstract first, then PMID, then DOI.
  int rich(Rec r) =>
      (r.abstract_.isNotEmpty ? 4 : 0) +
      (r.pmid.isNotEmpty ? 2 : 0) +
      (r.doi.isNotEmpty ? 1 : 0);

  void check(Rec x, Rec y) {
    final key = Project.pairKey(x.id, y.id);
    if (x.id == y.id || found.containsKey(key) || p.notDup.contains(key)) return;
    final sim = titleSimilarity(title[x.id]!, title[y.id]!);
    final dx = normDoi(x.doi), dy = normDoi(y.doi);
    final sameDoi = dx.isNotEmpty && dx == dy;
    final samePmid = x.pmid.isNotEmpty && x.pmid == y.pmid;
    final yx = int.tryParse(x.year), yy = int.tryParse(y.year);
    final yearOk = yx == null || yy == null || (yx - yy).abs() <= 1;
    final idClash = (dx.isNotEmpty && dy.isNotEmpty && dx != dy) ||
        (x.pmid.isNotEmpty && y.pmid.isNotEmpty && x.pmid != y.pmid);
    String? why;
    var certain = false;
    if ((sameDoi || samePmid) && sim >= .8) {
      why = '${sameDoi ? 'Same DOI' : 'Same PMID'} and matching title';
      certain = true;
    } else if (sameDoi || samePmid) {
      why = '${sameDoi ? 'Same DOI' : 'Same PMID'}, but titles differ';
    } else if (sim >= .9 && yearOk) {
      why = idClash
          ? 'Similar title, but different DOI or PMID'
          : 'Similar title and year';
    }
    if (why == null) return;
    final keepX = rich(x) >= rich(y);
    found[key] = DupPair(keepX ? x.id : y.id, keepX ? y.id : x.id, sim, why, certain);
  }

  final blocks = <String, List<Rec>>{};
  void block(String k, Rec r) => (blocks[k] ??= []).add(r);
  for (final r in recs) {
    final d = normDoi(r.doi), t = title[r.id]!;
    if (d.isNotEmpty) block('d$d', r);
    if (r.pmid.isNotEmpty) block('p${r.pmid}', r);
    if (t.isEmpty) continue;
    block('t$t', r);
    final words = t.split(' ').toSet().toList()
      ..sort((a, b) =>
          a.length != b.length ? b.length - a.length : a.compareTo(b));
    final w = words.take(4).toList();
    for (var i = 0; i < w.length; i++) {
      for (var j = i + 1; j < w.length; j++) {
        block('w${w[i]} ${w[j]}', r);
      }
    }
  }
  blocks.forEach((k, list) {
    if (list.length < 2) return;
    // Very common word pairs carry no information and would be slow.
    if (k.startsWith('w') && list.length > 60) return;
    if (!k.startsWith('w') && list.length > 60) {
      for (final r in list.skip(1)) {
        check(list.first, r);
      }
      return;
    }
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        check(list[i], list[j]);
      }
    }
  });
  return found.values.toList()
    ..sort((a, b) => a.certain != b.certain
        ? (a.certain ? -1 : 1)
        : b.score.compareTo(a.score));
}
