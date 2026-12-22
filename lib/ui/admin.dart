import 'package:material_ui/material_ui.dart';
import '../core/assign.dart';
import '../core/importers.dart';
import '../core/models.dart';
import '../store.dart';
import 'common.dart';

const _adminNote = Card(child: ListTile(leading: Icon(Icons.lock_outline), title: Text('Only an admin can change this page.')));

class SetupPage extends StatefulWidget {
  final Store s;
  const SetupPage(this.s, {super.key});
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  late final p = widget.s.project;
  late final name = TextEditingController(text: p.name);
  late final q = TextEditingController(text: p.question);
  late final crit = TextEditingController(text: p.criteria);
  late final reasons = TextEditingController(text: p.reasons.join('\n'));
  late final inc = TextEditingController(text: p.highlightInclude.join(', '));
  late final exc = TextEditingController(text: p.highlightExclude.join(', '));
  late int reviewers = p.reviewers;

  List<String> split(String s, Pattern by) => [for (final x in s.split(by)) if (x.trim().isNotEmpty) x.trim()];

  @override
  Widget build(BuildContext context) {
    final admin = widget.s.isAdmin;
    Widget field(TextEditingController c, String label, [int lines = 1]) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(controller: c, enabled: admin, minLines: lines, maxLines: lines == 1 ? 1 : 10, decoration: InputDecoration(labelText: label)));
    return PageBody('Setup', 'Write these before screening starts.', [
      if (!admin) _adminNote,
      field(name, 'Review title'),
      field(q, 'Review question (for example PICO)', 2),
      field(crit, 'Inclusion and exclusion criteria', 4),
      field(reasons, 'Full-text exclusion reasons, one per line (keys 1 to 9)', 4),
      field(inc, 'Highlight as relevant (separate with commas)'),
      field(exc, 'Highlight as a warning (separate with commas)'),
      const Text('Reviewers per article'),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<int>(
            segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2')), ButtonSegment(value: 3, label: Text('3'))],
            selected: {reviewers},
            onSelectionChanged: admin ? (v) => setState(() => reviewers = v.first) : null),
      ),
      if (reviewers == 1)
        const Card(child: ListTile(leading: Icon(Icons.warning_amber), title: Text('Cochrane requires two people to decide on full texts independently. Report it as a limitation if you use one.'))),
      const SizedBox(height: 16),
      if (admin)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
              onPressed: () {
                widget.s.send('project', {
                  'name': name.text.trim().isEmpty ? p.name : name.text.trim(),
                  'question': q.text.trim(), 'criteria': crit.text.trim(), 'reviewers': reviewers,
                  'reasons': split(reasons.text, '\n').isEmpty ? p.reasons : split(reasons.text, '\n'),
                  'hiInc': split(inc.text, ','), 'hiExc': split(exc.text, ','),
                });
                say(context, 'Setup saved.');
              },
              child: const Text('Save setup')),
        ),
    ], cite: const ['prismaP', 'cochrane4']);
  }
}

class AuthorsPage extends StatelessWidget {
  final Store s;
  const AuthorsPage(this.s, {super.key});

  Future<void> edit(BuildContext context, [Author? a]) async {
    final n = TextEditingController(text: a?.name), e = TextEditingController(text: a?.email), t = TextEditingController(text: a?.team);
    final roles = {...?a?.roles, if (a == null) 'reviewer'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(a == null ? 'Add author' : 'Edit author'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
                const SizedBox(height: 4),
                TextField(controller: n, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
                TextField(controller: e, decoration: const InputDecoration(labelText: 'Gmail address (optional)')),
                TextField(controller: t, decoration: const InputDecoration(labelText: 'Team (optional)')),
                Wrap(spacing: 8, children: [
                  for (final (k, l) in [('admin', 'Admin'), ('reviewer', 'Reviewer'), ('resolver', 'Conflict resolver')])
                    FilterChip(label: Text(l), selected: roles.contains(k), onSelected: (v) => set(() => v ? roles.add(k) : roles.remove(k))),
                ]),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, n.text.trim().isNotEmpty), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final id = a?.id ?? newId();
    s.send('author', {'id': id, 'name': n.text.trim(), 'email': e.text.trim(), 'team': t.text.trim(), 'roles': roles.toList(), 'active': a?.active ?? true});
    if (roles.contains('resolver') && !(a?.roles.contains('resolver') ?? false)) {
      for (final st in [ta, ft]) {
        s.send('resolvers', {'stage': st, 'ids': {...s.project.stages[st]!.resolvers, id}.toList()});
      }
    }
    if (context.mounted && roles.contains('admin') != s.project.authors[id]!.isAdmin) {
      say(context, 'A review must keep at least one admin.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = s.project;
    return PageBody('Authors', 'Everyone who works on this review.', [
      if (!s.isAdmin) _adminNote,
      for (final a in p.authors.values)
        Card(
          child: ListTile(
            leading: Icon(a.active ? Icons.person_outline : Icons.person_off_outlined),
            title: Text(a.name),
            subtitle: Text([if (!a.active) 'removed', a.roles.join(', '), a.team, a.email].where((x) => x.isNotEmpty).join('  ·  ')),
            trailing: !s.isAdmin
                ? null
                : Wrap(children: [
                    IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => edit(context, a)),
                    if (a.id != s.me)
                      IconButton(
                          tooltip: a.active ? 'Remove from review' : 'Bring back',
                          icon: Icon(a.active ? Icons.person_remove_outlined : Icons.person_add_outlined),
                          onPressed: () async {
                            if (a.active &&
                                !await confirm(context, 'Remove ${a.name}?', 'Votes already given are kept. Articles not yet voted on go back to unassigned.', 'Remove')) {
                              return;
                            }
                            if (a.active) {
                              for (final st in [ta, ft]) {
                                s.send('unassign', {'stage': st, 'author': a.id, 'rids': p.stages[st]!.assigned.keys.toList()});
                              }
                            }
                            s.send('author', {'id': a.id, 'name': a.name, 'email': a.email, 'team': a.team, 'roles': a.roles.toList(), 'active': !a.active});
                          }),
                  ]),
          ),
        ),
      const SizedBox(height: 12),
      if (s.isAdmin)
        Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: () => edit(context), icon: const Icon(Icons.person_add_outlined), label: const Text('Add author'))),
    ], cite: const ['cochrane4', 'icmrGuide']);
  }
}

const _sources = ['PubMed', 'Embase', 'Scopus', 'Web of Science', 'CENTRAL', 'CINAHL', 'PsycINFO', 'Google Scholar', 'ClinicalTrials.gov', 'CTRI', 'WHO ICTRP', 'Citation searching', 'Other'];

class ImportPage extends StatefulWidget {
  final Store s;
  const ImportPage(this.s, {super.key});
  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  String source = 'PubMed', kind = 'database';
  late String start = const {'ft', 'inc'}.contains(widget.s.project.startAt) ? widget.s.project.startAt : '';
  final custom = TextEditingController(), query = TextEditingController();
  late final date = TextEditingController(text: DateTime.now().toString().substring(0, 10));

  Future<void> run() async {
    final src = source == 'Other' ? custom.text.trim() : source;
    if (src.isEmpty) return say(context, 'Enter the name of the source.');
    final f = await pickText();
    if (f == null || !mounted) return;
    ImportResult r;
    try {
      r = parseRefs(f.text);
      if (r.records.isEmpty) throw const FormatException('No records were found in this file.');
    } catch (e) {
      return say(context, e is FormatException ? e.message : 'The file could not be read: $e');
    }
    final go = await confirm(
        context,
        'Import ${r.records.length} records from $src?',
        '${f.name} was read as ${r.format}.\n${r.missingAbstract} have no abstract.'
            '${r.skipped > 0 ? '\n${r.skipped} entries had no title and will be left out.' : ''}'
            '\n\nFirst record: ${r.records.first.title}',
        'Import');
    if (!go) return;
    final b = newId();
    for (final x in r.records) {
      x
        ..source = src
        ..batch = b;
    }
    widget.s.send('import', {
      'id': b, 'source': src, 'kind': kind, 'date': date.text.trim(), 'query': query.text.trim(), 'file': f.name, if (start.isNotEmpty) 'start': start,
      'records': [for (final x in r.records) x.toJson()],
    });
    query.clear();
    if (mounted) say(context, '${r.records.length} records imported. Next, check duplicates.');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return PageBody('Import', 'Upload one export file for each database: RIS, NBIB, BibTeX, CSV or EndNote XML. Different formats are combined into one list.', [
      if (!s.isAdmin) _adminNote,
      if (s.isAdmin) ...[
        Wrap(spacing: 16, runSpacing: 16, children: [
          DropdownMenu<String>(
              label: const Text('Source'), initialSelection: source, width: 220,
              dropdownMenuEntries: [for (final x in _sources) DropdownMenuEntry(value: x, label: x)],
              onSelected: (v) => setState(() {
                    source = v!;
                    kind = const {'ClinicalTrials.gov', 'CTRI', 'WHO ICTRP'}.contains(v)
                        ? 'register'
                        : const {'Google Scholar', 'Citation searching'}.contains(v) ? 'other' : 'database';
                  })),
          DropdownMenu<String>(
              key: ValueKey(kind), label: const Text('Counted in PRISMA as'), initialSelection: kind, width: 220,
              dropdownMenuEntries: const [
                DropdownMenuEntry(value: 'database', label: 'Database'),
                DropdownMenuEntry(value: 'register', label: 'Register'),
                DropdownMenuEntry(value: 'other', label: 'Other source'),
              ],
              onSelected: (v) => kind = v!),
          DropdownMenu<String>(
              label: const Text('These articles are'), initialSelection: start, width: 260,
              dropdownMenuEntries: const [
                DropdownMenuEntry(value: '', label: 'Not screened yet'),
                DropdownMenuEntry(value: 'ft', label: 'Ready for full-text screening'),
                DropdownMenuEntry(value: 'inc', label: 'Already included'),
              ],
              onSelected: (v) => start = v!),
          SizedBox(width: 200, child: TextField(controller: date, decoration: const InputDecoration(labelText: 'Search date'))),
          if (source == 'Other') SizedBox(width: 220, child: TextField(controller: custom, decoration: const InputDecoration(labelText: 'Source name'))),
        ]),
        const SizedBox(height: 16),
        TextField(controller: query, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Full search text, exactly as you ran it')),
        const SizedBox(height: 16),
        Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: run, icon: const Icon(Icons.upload_file), label: const Text('Choose file'))),
        const SizedBox(height: 24),
      ],
      Text('Imported searches', style: Theme.of(context).textTheme.titleMedium),
      if (s.project.batches.isEmpty) const Text('Nothing imported yet.'),
      for (final b in s.project.batches.values)
        Card(child: ListTile(title: Text('${b.source}: ${b.count} records'), subtitle: Text('Searched ${b.date}. File ${b.file}.\n${b.query.isEmpty ? 'No search text recorded. PRISMA asks for it.' : b.query}'))),
    ], cite: const ['prismaS', 'cochrane4']);
  }
}

class AssignPage extends StatefulWidget {
  final Store s;
  const AssignPage(this.s, {super.key});
  @override
  State<AssignPage> createState() => _AssignPageState();
}

class _AssignPageState extends State<AssignPage> {
  String stage = ta;
  bool byTeam = false;
  final chosen = <String>{};
  final share = <String, double>{};
  String? teamA, teamB;
  final count = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = s.project, st = p.stages[stage]!;
    final open = [for (final id in p.pool(stage)) if ((st.assigned[id]?.length ?? 0) < p.reviewers && p.status(stage, id) == Status.unassigned) id];
    final people = p.activeAuthors.where((a) => a.roles.contains('reviewer')).toList();
    final teams = {for (final a in people) if (a.team.isNotEmpty) a.team}.toList()..sort();
    List<String> team(String? t) => [for (final a in people) if (a.team == t) a.id];

    void go() {
      final slots = byTeam ? [team(teamA), team(teamB)] : [for (var i = 0; i < p.reviewers; i++) chosen.toList()];
      if (byTeam && (teamA == null || teamB == null || teamA == teamB)) return say(context, 'Choose two different teams.');
      if (byTeam && p.reviewers != 2) return say(context, 'Team pairing needs two reviewers per article. Change this in Setup.');
      if (!byTeam && chosen.length < p.reviewers) return say(context, 'Choose at least ${p.reviewers} reviewers.');
      final n = int.tryParse(count.text.trim()) ?? open.length;
      final ids = ([...open]..shuffle()).take(n).toList();
      if (ids.isEmpty) return say(context, 'There is nothing to assign.');
      final map = distribute(records: ids, slots: slots, already: st.assigned, weights: byTeam ? const {} : share);
      s.send('assign', {'stage': stage, 'map': map});
      say(context, '${map.length} articles assigned.');
    }

    return PageBody('Assign', '${open.length} articles still need reviewers. Each article goes to ${p.reviewers} reviewer${p.reviewers == 1 ? '' : 's'}.', [
      if (!s.isAdmin) _adminNote,
      Align(alignment: Alignment.centerLeft, child: StagePicker(stage, (v) => setState(() => stage = v))),
      const SizedBox(height: 16),
      if (s.isAdmin) ...[
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pair two teams'), subtitle: const Text('One reviewer from each team for every article.'),
            value: byTeam, onChanged: (v) => setState(() => byTeam = v)),
        if (byTeam)
          teams.length < 2
              ? const Text('Give at least two teams of reviewers a team name in Authors first.')
              : Wrap(spacing: 16, runSpacing: 16, children: [
                  for (final first in [true, false])
                    DropdownMenu<String>(
                        label: Text(first ? 'First team' : 'Second team'),
                        dropdownMenuEntries: [for (final t in teams) DropdownMenuEntry(value: t, label: '$t (${team(t).length})')],
                        onSelected: (v) => first ? teamA = v : teamB = v),
                ])
        else
          for (final a in people)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(a.name),
              value: chosen.contains(a.id),
              onChanged: (v) => setState(() => v! ? chosen.add(a.id) : chosen.remove(a.id)),
              secondary: !chosen.contains(a.id)
                  ? null
                  : DropdownButton<double>(
                      value: share[a.id] ?? 1,
                      items: const [
                        DropdownMenuItem(value: .5, child: Text('Half share')),
                        DropdownMenuItem(value: 1, child: Text('Equal share')),
                        DropdownMenuItem(value: 2, child: Text('Double share')),
                      ],
                      onChanged: (v) => setState(() => share[a.id] = v!)),
            ),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 260, child: TextField(controller: count, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'How many articles (blank for all)'))),
          FilledButton(onPressed: go, child: const Text('Assign at random')),
        ]),
        const SizedBox(height: 8),
        const Text('For a pilot, assign a small number first and check Agreement before assigning the rest.'),
        const SizedBox(height: 24),
      ],
      Text('Progress', style: Theme.of(context).textTheme.titleMedium),
      for (final a in p.activeAuthors)
        if (p.assignedCount(stage, a.id) > 0)
          ListTile(
            title: Text(a.name),
            subtitle: LinearProgressIndicator(value: p.decidedCount(stage, a.id) / p.assignedCount(stage, a.id)),
            trailing: Text('${p.decidedCount(stage, a.id)} of ${p.assignedCount(stage, a.id)}'),
          ),
    ], cite: const ['cochrane4', 'icmrGuide']);
  }
}
