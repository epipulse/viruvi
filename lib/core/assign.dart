import 'dart:math';

/// Shares records out. [slots] has one entry per reviewer needed; each entry
/// lists who may fill it. Two reviewers from one group: [[a,b,c],[a,b,c]].
/// One reviewer from each of two teams: [[a,b],[c,d]].
/// [weights] sets relative workload (default equal).
Map<String, List<String>> distribute({
  required List<String> records,
  required List<List<String>> slots,
  Map<String, Set<String>> already = const {},
  Map<String, double> weights = const {},
  int? seed,
}) {
  final rng = Random(seed);
  final load = <String, double>{};
  for (final s in slots) {
    for (final a in s) {
      load[a] = 0;
    }
  }
  final order = [...records]..shuffle(rng);
  for (final r in order) {
    for (final a in already[r] ?? const <String>{}) {
      if (load.containsKey(a)) load[a] = load[a]! + 1;
    }
  }
  final out = <String, List<String>>{};
  for (final r in order) {
    final used = {...?already[r]};
    final open = [...slots];
    // Existing reviewers already fill a slot they are eligible for.
    for (final a in used) {
      final i = open.indexWhere((s) => s.contains(a));
      if (i >= 0) {
        open.removeAt(i);
      } else if (open.isNotEmpty) {
        open.removeLast();
      }
    }
    final add = <String>[];
    for (final s in open) {
      final can = [
        for (final a in s)
          if (!used.contains(a) && (weights[a] ?? 1) > 0) a
      ];
      if (can.isEmpty) continue;
      double cost(String a) => load[a]! / (weights[a] ?? 1);
      final best = can.map(cost).reduce(min);
      final ties = can.where((a) => cost(a) - best < 1e-9).toList();
      final pick = ties[rng.nextInt(ties.length)];
      load[pick] = load[pick]! + 1;
      used.add(pick);
      add.add(pick);
    }
    if (add.isNotEmpty) out[r] = add;
  }
  return out;
}
