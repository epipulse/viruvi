import 'models.dart';

/// Current state of a review, rebuilt from its events.
class Project {
  final events = <String, Ev>{};

  String name = '', question = '', criteria = '';
  int reviewers = 2;
  List<String> reasons = [...defaultReasons];
  List<String> highlightInclude = [], highlightExclude = [];
  final authors = <String, Author>{};
  final batches = <String, Batch>{};
  final records = <String, Rec>{};
  final parent = <String, String>{}; // duplicate -> kept record
  final notDup = <String>{};
  final stages = {ta: StageState(), ft: StageState()};
  final labels = <String, Set<String>>{};
  final privateLabels = <String, Map<String, Set<String>>>{};
  final notRetrieved = <String>{};
  final pdf = <String, String>{};
  final study = <String, String>{}; // report -> main report of the study

  Project();
  factory Project.from(Iterable<Ev> evs) => Project()..merge(evs);

  static String pairKey(String a, String b) =>
      a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  /// Adds unseen events. Returns how many were new.
  int merge(Iterable<Ev> evs) {
    final fresh = [for (final e in evs) if (!events.containsKey(e.id)) e];
    if (fresh.isEmpty) return 0;
    for (final e in fresh) {
      events[e.id] = e;
    }
    _rebuild();
    return fresh.length;
  }

  int get lastTs => _lastTs;
  int _lastTs = 0;

  /// Fast path for a local change that is newer than everything known.
  void add(Ev e) {
    if (e.ts < _lastTs) {
      merge([e]);
      return;
    }
    events[e.id] = e;
    _apply(e);
    _lastTs = e.ts;
    _cache.clear();
  }

  void _rebuild() {
    name = question = criteria = '';
    reviewers = 2;
    reasons = [...defaultReasons];
    highlightInclude = [];
    highlightExclude = [];
    for (final m in <Map>[authors, batches, records, parent, labels,
        privateLabels, pdf, study]) {
      m.clear();
    }
    notDup.clear();
    notRetrieved.clear();
    stages[ta] = StageState();
    stages[ft] = StageState();
    _cache.clear();
    final all = events.values.toList()
      ..sort((a, b) => a.ts != b.ts ? a.ts.compareTo(b.ts) : a.id.compareTo(b.id));
    for (final e in all) {
      _apply(e);
    }
    _lastTs = all.isEmpty ? 0 : all.last.ts;
  }

  bool _isAdmin(String id) => authors[id]?.isAdmin ?? false;

  void _apply(Ev e) {
    final d = e.data;
    const adminOnly = {'project', 'author', 'import', 'assign', 'unassign',
        'resolvers', 'dup.mark', 'dup.clear', 'dup.no'};
    // The first author bootstraps the project; afterwards roles are enforced.
    if (adminOnly.contains(e.type) && authors.isNotEmpty && !_isAdmin(e.actor)) {
      return;
    }
    switch (e.type) {
      case 'project':
        name = d['name'] ?? name;
        question = d['question'] ?? question;
        criteria = d['criteria'] ?? criteria;
        reviewers = d['reviewers'] ?? reviewers;
        if (d['reasons'] != null) reasons = List<String>.from(d['reasons']);
        if (d['hiInc'] != null) highlightInclude = List<String>.from(d['hiInc']);
        if (d['hiExc'] != null) highlightExclude = List<String>.from(d['hiExc']);
      case 'author':
        final a = Author(d['id'], d['name'], d['email'] ?? '', d['team'] ?? '',
            Set<String>.from(d['roles']), active: d['active'] ?? true);
        final otherAdmin =
            authors.values.any((x) => x.id != a.id && x.isAdmin && x.active);
        if (authors.isNotEmpty && !otherAdmin && !(a.isAdmin && a.active)) return;
        authors[a.id] = a;
      case 'import':
        final b = Batch(d['id'], d['source'], d['kind'], d['date'] ?? '',
            d['query'] ?? '', d['file'] ?? '', (d['records'] as List).length);
        batches[b.id] = b;
        for (final r in d['records']) {
          final rec = Rec.fromJson(Map<String, dynamic>.from(r));
          records[rec.id] = rec;
        }
      case 'dup.mark':
        final a = root(d['dup']), b = root(d['keep']);
        if (a != b && records.containsKey(a) && records.containsKey(b)) {
          parent[a] = b;
        }
      case 'dup.clear':
        parent.remove(d['rid']);
      case 'dup.no':
        notDup.add(pairKey(d['a'], d['b']));
      case 'assign':
        final m = stages[d['stage']]!.assigned;
        (d['map'] as Map).forEach((rid, list) =>
            m.putIfAbsent(rid, () => {}).addAll(List<String>.from(list)));
      case 'claim': // an author picks articles from the open pool
        final m = stages[d['stage']]!.assigned;
        for (final rid in d['rids']) {
          final s = m.putIfAbsent(rid, () => {});
          if (s.length < reviewers) s.add(e.actor);
        }
      case 'unassign':
        final st = stages[d['stage']]!;
        for (final rid in d['rids']) {
          st.assigned[rid]?.removeWhere((a) =>
              (d['author'] == null || a == d['author']) &&
              st.decisions[rid]?[a] == null);
        }
      case 'decide':
        final st = stages[d['stage']]!;
        final rid = d['rid'] as String;
        if (!(st.assigned[rid]?.contains(e.actor) ?? false)) return;
        final m = st.decisions.putIfAbsent(rid, () => {});
        final old = m[e.actor];
        // Independent votes are locked once all votes are in, so agreement
        // statistics cannot change later. A short window allows a slip fix.
        if (old != null && locked(d['stage'], rid) && e.ts - old.ts > 120000) {
          return;
        }
        if (st.resolutions.containsKey(rid)) return;
        if (d['value'] == null) {
          m.remove(e.actor);
        } else {
          m[e.actor] = Decision(e.actor, d['value'], d['reason'] ?? '',
              d['note'] ?? '', e.ts);
        }
      case 'resolvers':
        stages[d['stage']]!.resolvers = Set<String>.from(d['ids']);
      case 'resolve':
        final st = stages[d['stage']]!;
        if (!canResolve(d['stage'], d['rid'], e.actor)) return;
        st.resolutions[d['rid']] = Decision(
            e.actor, d['value'], d['reason'] ?? '', d['note'] ?? '', e.ts);
      case 'signoff':
        stages[d['stage']]!.signoffs[e.actor] = e.ts;
      case 'label':
        final set = d['private'] == true
            ? privateLabels
                .putIfAbsent(e.actor, () => {})
                .putIfAbsent(d['rid'], () => {})
            : labels.putIfAbsent(d['rid'], () => {});
        d['on'] == true ? set.add(d['label']) : set.remove(d['label']);
      case 'retrieval':
        d['ok'] == true
            ? notRetrieved.remove(d['rid'])
            : notRetrieved.add(d['rid']);
      case 'pdf':
        pdf[d['rid']] = d['path'];
        notRetrieved.remove(d['rid']);
      case 'study':
        final main = d['main'];
        main == null || main == d['rid']
            ? study.remove(d['rid'])
            : study[d['rid']] = main;
    }
  }

  // ---- duplicates -------------------------------------------------------

  String root(String id) {
    final seen = <String>{};
    while (parent.containsKey(id) && seen.add(id)) {
      id = parent[id]!;
    }
    return id;
  }

  final _cache = <String, Object>{};
  T _memo<T extends Object>(String k, T Function() f) =>
      (_cache[k] ??= f()) as T;

  /// Kept records, with blanks filled from their merged duplicates.
  Map<String, Rec> get unique => _memo('unique', () {
        final out = <String, Rec>{};
        for (final r in records.values) {
          if (!parent.containsKey(r.id)) out[r.id] = Rec.fromJson(r.toJson());
        }
        for (final r in records.values) {
          if (!parent.containsKey(r.id)) continue;
          final k = out[root(r.id)];
          if (k == null) continue;
          if (k.abstract_.isEmpty) k.abstract_ = r.abstract_;
          if (k.doi.isEmpty) k.doi = r.doi;
          if (k.pmid.isEmpty) k.pmid = r.pmid;
          if (k.authors.isEmpty) k.authors = r.authors;
          if (k.year.isEmpty) k.year = r.year;
          if (k.journal.isEmpty) k.journal = r.journal;
          if (k.url.isEmpty) k.url = r.url;
          if (k.keywords.isEmpty) k.keywords = r.keywords;
        }
        return out;
      });

  Map<String, Set<String>> get _sources => _memo('sources', () {
        final m = <String, Set<String>>{};
        for (final r in records.values) {
          m.putIfAbsent(root(r.id), () => {}).add(r.source);
        }
        return m;
      });

  /// All databases a kept record came from, including merged copies.
  Set<String> sourcesOf(String rid) => _sources[rid] ?? const {};

  // ---- screening --------------------------------------------------------

  /// Records that belong to a stage.
  List<String> pool(String stage) => _memo('pool$stage', () => stage == ta
      ? unique.keys.toList()
      : [
          for (final id in unique.keys)
            if (status(ta, id) == Status.include) id
        ]);

  int required(String stage, String rid) {
    final n = stages[stage]!.assigned[rid]?.length ?? 0;
    return n > reviewers ? n : reviewers;
  }

  /// True when every required independent vote has been given.
  bool complete(String stage, String rid) =>
      (stages[stage]!.decisions[rid]?.length ?? 0) >= required(stage, rid);

  bool locked(String stage, String rid) =>
      reviewers > 1 && complete(stage, rid);

  Status status(String stage, String rid) {
    final st = stages[stage]!;
    final res = st.resolutions[rid];
    if (res != null) {
      return res.value == 'include' ? Status.include : Status.exclude;
    }
    final ds = st.decisions[rid]?.values.toList() ?? const <Decision>[];
    if (!complete(stage, rid)) {
      final assigned = st.assigned[rid]?.length ?? 0;
      return assigned < reviewers ? Status.unassigned : Status.pending;
    }
    final v = ds.map((d) => d.value).toSet();
    if (stage == ta) {
      // Over-inclusive on purpose: a record leaves only if everyone excludes.
      if (!v.contains('exclude')) return Status.include;
      return v.length == 1 ? Status.exclude : Status.conflict;
    }
    if (v.length > 1 || v.contains('maybe')) return Status.conflict;
    if (v.single == 'include') return Status.include;
    return ds.map((d) => d.reason).toSet().length == 1
        ? Status.exclude
        : Status.conflict;
  }

  /// Agreed exclusion reason for a full-text report.
  String reasonFor(String stage, String rid) {
    final st = stages[stage]!;
    return st.resolutions[rid]?.reason ??
        (st.decisions[rid]?.values.first.reason ?? '');
  }

  /// Resolvers cannot settle a conflict in which they voted, unless they are
  /// recording the outcome of a discussion and no resolver team was set.
  bool canResolve(String stage, String rid, String who) {
    if (status(stage, rid) != Status.conflict) return false;
    final st = stages[stage]!;
    if (st.resolvers.isEmpty) return _isAdmin(who);
    return st.resolvers.contains(who) &&
        !(st.decisions[rid]?.containsKey(who) ?? false);
  }

  /// Other reviewers' votes may be shown only when the vote is complete.
  bool canSeeVotes(String stage, String rid) => complete(stage, rid);

  List<String> queue(String stage, String who) => [
        for (final id in pool(stage))
          if ((stages[stage]!.assigned[id]?.contains(who) ?? false) &&
              !(stages[stage]!.decisions[id]?.containsKey(who) ?? false) &&
              !stages[stage]!.resolutions.containsKey(id) &&
              !(stage == ft && notRetrieved.contains(id)))
            id
      ];

  int assignedCount(String stage, String who) => pool(stage)
      .where((id) => stages[stage]!.assigned[id]?.contains(who) ?? false)
      .length;
  int decidedCount(String stage, String who) => pool(stage)
      .where((id) => stages[stage]!.decisions[id]?.containsKey(who) ?? false)
      .length;

  List<String> conflicts(String stage) =>
      [for (final id in pool(stage)) if (status(stage, id) == Status.conflict) id];

  List<Author> get activeAuthors =>
      authors.values.where((a) => a.active).toList();
}
