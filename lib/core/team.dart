import 'models.dart';
import 'project.dart';

/// One author's work at one stage, for the admin's performance page.
class Performance {
  final Author author;
  final int assigned, done, include, exclude, maybe, conflicts, changed, compared, agreed;
  final double? secondsPerArticle;
  final int? lastActive;
  Performance(this.author, this.assigned, this.done, this.include, this.exclude,
      this.maybe, this.conflicts, this.changed, this.compared, this.agreed,
      this.secondsPerArticle, this.lastActive);
  int get left => assigned - done;
}

/// [changed] counts settled conflicts whose final answer differed from the
/// author's vote. Pace is the median gap between votes under 10 minutes.
Performance performance(Project p, String stage, Author a) {
  final st = p.stages[stage]!;
  final n = {'include': 0, 'exclude': 0, 'maybe': 0};
  var conflicts = 0, changed = 0, compared = 0, agreed = 0;
  final times = <int>[];
  for (final rid in p.pool(stage)) {
    final d = st.decisions[rid]?[a.id];
    if (d == null) continue;
    n[d.value] = (n[d.value] ?? 0) + 1;
    times.add(d.ts);
    if (!p.complete(stage, rid)) continue;
    String side(String v) => v == 'exclude' ? 'exclude' : 'include';
    for (final o in st.decisions[rid]!.values) {
      if (o.by == a.id) continue;
      compared++;
      if (side(o.value) == side(d.value)) agreed++;
    }
    final res = st.resolutions[rid];
    if (res != null || p.status(stage, rid) == Status.conflict) conflicts++;
    if (res != null && side(res.value) != side(d.value)) changed++;
  }
  times.sort();
  final gaps = [
    for (var i = 1; i < times.length; i++)
      if (times[i] - times[i - 1] < 600000) (times[i] - times[i - 1]) / 1000
  ]..sort();
  return Performance(a, p.assignedCount(stage, a.id), times.length, n['include']!,
      n['exclude']!, n['maybe']!, conflicts, changed, compared, agreed,
      gaps.isEmpty ? null : gaps[gaps.length ~/ 2], times.isEmpty ? null : times.last);
}

/// One row per article: details, each reviewer, each team, then the outcome.
/// Votes stay hidden until everyone assigned has voted.
List<List<String>> decisionTable(Project p, String stage) {
  final st = p.stages[stage]!;
  final au = [
    for (final a in p.authors.values)
      if (a.active || st.decisions.values.any((m) => m.containsKey(a.id))) a
  ];
  final teams = {for (final a in au) if (a.team.isNotEmpty) a.team}.toList()..sort();
  final rows = <List<String>>[
    [
      'Record ID', 'Title', 'Authors', 'Year', 'Journal', 'DOI', 'Found in',
      for (final a in au) a.team.isEmpty ? a.name : '${a.name} (${a.team})',
      for (final t in teams) ...['$t: votes', '$t: completed'],
      'Votes in', 'Completed', 'Conflict', 'Settled by', 'Final decision', 'Reason', 'AI suggestion',
    ]
  ];
  for (final rid in p.pool(stage)) {
    final r = p.unique[rid]!, ds = st.decisions[rid] ?? const <String, Decision>{};
    final who = st.assigned[rid] ?? const <String>{};
    final open = p.canSeeVotes(stage, rid), s = p.status(stage, rid), res = st.resolutions[rid];
    String vote(Author a) => ds[a.id] == null
        ? (who.contains(a.id) ? 'waiting' : '')
        : !open ? 'voted' : ds[a.id]!.value + (ds[a.id]!.reason.isEmpty ? '' : ' (${ds[a.id]!.reason})');
    rows.add([
      rid, r.title, r.authors, r.year, r.journal, r.doi, p.sourcesOf(rid).join('; '),
      for (final a in au) vote(a),
      for (final t in teams) ...() {
        final m = [for (final a in au) if (a.team == t && who.contains(a.id)) a];
        final k = m.where((a) => ds.containsKey(a.id)).length;
        return [
          m.map((a) => '${a.name}: ${vote(a)}').join('; '),
          m.isEmpty ? '' : k == m.length ? 'yes' : '$k of ${m.length}',
        ];
      }(),
      '${ds.length} of ${p.required(stage, rid)}',
      open ? 'yes' : 'no',
      res != null ? 'settled' : s == Status.conflict ? 'yes' : open ? 'no' : '',
      res == null ? '' : p.authors[res.by]?.name ?? '',
      s == Status.include || s == Status.exclude ? s.name : '',
      s == Status.exclude ? p.reasonFor(stage, rid) : '',
      open && p.ai[stage]![rid] != null ? '${p.ai[stage]![rid]!.value}: ${p.ai[stage]![rid]!.reason}' : '',
    ]);
  }
  return rows;
}
