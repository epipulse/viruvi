import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/dedup.dart';
import '../core/models.dart';
import '../core/project.dart';
import '../store.dart';
import 'common.dart';

class ScreenPage extends StatefulWidget {
  final Store s;
  const ScreenPage(this.s, {super.key});
  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> {
  String stage = ta, note = '';
  String? last; // last voted article, for undo
  String? revisit;
  final focus = FocusNode();
  Store get s => widget.s;
  Project get p => s.project;

  @override
  void initState() {
    super.initState();
    // Take the keyboard from the menu so hotkeys work at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus.requestFocus();
    });
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  String? get current {
    if (revisit != null) return revisit;
    final q = p.queue(stage, s.me);
    return q.isEmpty ? null : q.first;
  }

  Future<void> vote(String v, [String? reason]) async {
    final id = current;
    if (id == null) return;
    if (stage == ft && v == 'exclude' && reason == null) {
      reason = await showDialog<String>(
        context: context,
        builder: (d) => SimpleDialog(title: const Text('Why is this report excluded?'), children: [
          for (final (i, r) in p.reasons.indexed)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, r), child: Text('${i + 1}. $r')),
        ]),
      );
      if (reason == null || !mounted) return;
    }
    s.send('decide', {'stage': stage, 'rid': id, 'value': v, 'reason': reason ?? '', 'note': note});
    setState(() {
      last = id;
      revisit = null;
      note = '';
    });
    focus.requestFocus();
  }

  void undo() {
    final id = last;
    if (id == null) return say(context, 'There is nothing to undo.');
    s.send('decide', {'stage': stage, 'rid': id, 'value': null});
    if (p.stages[stage]!.decisions[id]?[s.me] != null) {
      say(context, 'All votes are in for that article, so it can no longer be changed.');
    } else {
      setState(() => revisit = id);
    }
    last = null;
  }

  Future<void> label() async {
    final id = current;
    if (id == null) return;
    final known = {for (final l in p.labels.values) ...l, 'Discuss', 'Background', 'Contact author'}.toList()..sort();
    await showDialog(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        final on = p.labels[id] ?? {}, mine = p.privateLabels[s.me]?[id] ?? {};
        return AlertDialog(
          title: const Text('Labels'),
          content: SizedBox(
            width: 420,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final l in known)
                FilterChip(label: Text(l), selected: on.contains(l), onSelected: (v) {
                  s.send('label', {'rid': id, 'label': l, 'on': v});
                  set(() {});
                }),
              for (final l in mine)
                InputChip(avatar: const Icon(Icons.lock_outline, size: 16), label: Text(l), onDeleted: () {
                  s.send('label', {'rid': id, 'label': l, 'on': false, 'private': true});
                  set(() {});
                }),
            ]),
          ),
          actions: [
            for (final private in [false, true])
              TextButton(
                  onPressed: () async {
                    final t = await askText(d, private ? 'New private label' : 'New shared label', label: 'Label');
                    if (t == null || t.isEmpty) return;
                    s.send('label', {'rid': id, 'label': t, 'on': true, 'private': private});
                    if (!private) known.add(t);
                    set(() {});
                  },
                  child: Text(private ? 'New private' : 'New shared')),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Done')),
          ],
        );
      }),
    );
    focus.requestFocus();
  }

  Future<void> addNote() async {
    final t = await askText(context, 'Note for this vote', initial: note, label: 'Note');
    if (t != null && mounted) setState(() => note = t);
    focus.requestFocus();
  }

  KeyEventResult onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey.keyLabel.toLowerCase();
    final n = int.tryParse(k);
    if (n != null && stage == ft && n > 0 && n <= p.reasons.length) {
      vote('exclude', p.reasons[n - 1]);
      return KeyEventResult.handled;
    }
    final f = {
      'i': () => vote('include'), 'e': () => vote('exclude'), 'm': () => vote('maybe'),
      'u': undo, 'l': label, 'n': addNote,
    }[k];
    f?.call();
    return f == null ? KeyEventResult.ignored : KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final id = current;
    final done = p.decidedCount(stage, s.me), all = p.assignedCount(stage, s.me);
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: onKey,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StagePicker(stage, (v) => setState(() {
                  stage = v;
                  revisit = last = null;
                })),
            Text('$done of $all done'),
            const Cite(['cochrane4', 'icmrGuide']),
          ]),
        ),
        if (all > 0) LinearProgressIndicator(value: done / all),
        Expanded(child: id == null ? empty(all) : article(id)),
        if (id != null) bar(),
      ]),
    );
  }

  Widget empty(int all) {
    final open = [
      for (final id in p.pool(stage))
        if (p.status(stage, id) == Status.unassigned && !(p.stages[stage]!.assigned[id]?.contains(s.me) ?? false)) id
    ];
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          Text(all == 0 ? 'No articles are assigned to you at this stage.' : 'You have voted on all your articles.',
              style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          if (all > 0 && p.stages[stage]!.signoffs[s.me] == null)
            FilledButton(onPressed: () => s.send('signoff', {'stage': stage}), child: const Text('Sign off my batch')),
          if (last != null) TextButton(onPressed: undo, child: const Text('Undo last vote')),
          if (open.isNotEmpty)
            OutlinedButton(
                onPressed: () => s.send('claim', {'stage': stage, 'rids': open.take(10).toList()}),
                child: Text('Take ${open.length < 10 ? open.length : 10} of ${open.length} unassigned articles')),
        ]),
      ),
    );
  }

  Widget article(String id) {
    final r = p.unique[id]!;
    return Dismissible(
      key: ValueKey('$stage$id${p.events.length}'),
      confirmDismiss: (dir) async {
        await vote(dir == DismissDirection.startToEnd ? 'include' : 'exclude');
        return false; // the next article is drawn from the queue instead
      },
      background: Container(
          color: Theme.of(context).colorScheme.primaryContainer, alignment: Alignment.centerLeft,
          padding: const EdgeInsets.all(24), child: const Text('Include')),
      secondaryBackground: Container(
          color: Theme.of(context).colorScheme.errorContainer, alignment: Alignment.centerRight,
          padding: const EdgeInsets.all(24), child: const Text('Exclude')),
      child: Container(
        color: Theme.of(context).colorScheme.surface,
        alignment: Alignment.topLeft,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              RecordView(r, sources: p.sourcesOf(id), good: p.highlightInclude, bad: p.highlightExclude),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final l in p.labels[id] ?? const <String>{}) Chip(label: Text(l)),
                for (final l in p.privateLabels[s.me]?[id] ?? const <String>{})
                  Chip(avatar: const Icon(Icons.lock_outline, size: 16), label: Text(l)),
                if (note.isNotEmpty) Chip(avatar: const Icon(Icons.notes, size: 16), label: Text(note)),
              ]),
              if (stage == ft) fullTextTools(id, r),
            ]),
          ),
        ),
      ),
    );
  }

  Widget fullTextTools(String id, Rec r) => Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(
            onPressed: () async {
              final t = await askText(context, 'Link to the PDF', initial: p.pdf[id] ?? '', label: 'Google Drive or web link');
              if (t != null && t.isNotEmpty) s.send('pdf', {'rid': id, 'path': t});
            },
            child: Text(p.pdf[id] == null ? 'Add PDF link' : 'Change PDF link')),
        if (p.pdf[id] != null || r.doi.isNotEmpty)
          OutlinedButton(
              onPressed: () {
                final u = Uri.tryParse(p.pdf[id] ?? 'https://doi.org/${r.doi}');
                if (u == null || !{'http', 'https'}.contains(u.scheme)) {
                  say(context, 'That link is not a web address.');
                } else {
                  launchUrl(u, mode: LaunchMode.externalApplication);
                }
              },
              child: Text(p.pdf[id] == null ? 'Open DOI page' : 'Open PDF')),
        OutlinedButton(
            onPressed: () => s.send('retrieval', {'rid': id, 'ok': false}),
            child: const Text('Not retrieved')),
        OutlinedButton(
            onPressed: () async {
              final main = await showDialog<String>(
                context: context,
                builder: (d) => SimpleDialog(title: const Text('This report belongs to the same study as'), children: [
                  if (p.study[id] != null)
                    SimpleDialogOption(onPressed: () => Navigator.pop(d, id), child: const Text('Remove the link')),
                  for (final o in p.pool(ft))
                    if (o != id && p.study[o] == null)
                      SimpleDialogOption(onPressed: () => Navigator.pop(d, o), child: Text(p.unique[o]!.title)),
                ]),
              );
              if (main != null) s.send('study', {'rid': id, 'main': main});
            },
            child: Text(p.study[id] == null ? 'Link to study' : 'Linked to a study')),
      ]);

  Widget bar() => GestureDetector(
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -200) vote('maybe');
        },
        child: Material(
          elevation: 3,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error, foregroundColor: Theme.of(context).colorScheme.onError),
                  onPressed: () => vote('exclude'), child: const Text('Exclude (E)')),
              FilledButton.tonal(onPressed: () => vote('maybe'), child: const Text('Maybe (M)')),
              FilledButton(onPressed: () => vote('include'), child: const Text('Include (I)')),
              TextButton(onPressed: undo, child: const Text('Undo (U)')),
              TextButton(onPressed: label, child: const Text('Label (L)')),
              TextButton(onPressed: addNote, child: const Text('Note (N)')),
            ]),
          ),
        ),
      );
}

class ConflictsPage extends StatefulWidget {
  final Store s;
  const ConflictsPage(this.s, {super.key});
  @override
  State<ConflictsPage> createState() => _ConflictsPageState();
}

class _ConflictsPageState extends State<ConflictsPage> {
  String stage = ta;
  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = s.project, st = p.stages[stage]!;
    final list = p.conflicts(stage);
    Future<void> settle(String id, String v) async {
      String? reason;
      if (v == 'exclude' && stage == ft) {
        reason = await showDialog<String>(
            context: context,
            builder: (d) => SimpleDialog(title: const Text('Agreed reason'), children: [
                  for (final r in p.reasons) SimpleDialogOption(onPressed: () => Navigator.pop(d, r), child: Text(r)),
                ]));
        if (reason == null) return;
      }
      if (!context.mounted) return;
      final note = await askText(context, 'How was this settled?', label: 'Short note (optional)');
      if (note == null) return;
      s.send('resolve', {'stage': stage, 'rid': id, 'value': v, 'reason': reason ?? '', 'note': note});
    }

    return PageBody('Conflicts', 'Articles where the reviewers disagreed. Discuss first, then record the final decision.', [
      Align(alignment: Alignment.centerLeft, child: StagePicker(stage, (v) => setState(() => stage = v))),
      const SizedBox(height: 16),
      Text('Who resolves conflicts at this stage?', style: Theme.of(context).textTheme.titleMedium),
      Text(st.resolvers.isEmpty
          ? 'Nobody is chosen, so the admin records the outcome of the discussion.'
          : 'A resolver cannot settle an article they voted on.'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in p.activeAuthors)
          FilterChip(
              label: Text(a.name),
              selected: st.resolvers.contains(a.id),
              onSelected: !s.isAdmin
                  ? null
                  : (v) => s.send('resolvers', {
                        'stage': stage,
                        'ids': v ? [...st.resolvers, a.id] : ([...st.resolvers]..remove(a.id)),
                      })),
      ]),
      const SizedBox(height: 16),
      Text('${list.length} to resolve', style: Theme.of(context).textTheme.titleMedium),
      for (final id in list.take(100))
        Card(
          child: ExpansionTile(
            title: Text(p.unique[id]!.title),
            subtitle: Text([
              for (final d in st.decisions[id]!.values)
                '${p.authors[d.by]?.name}: ${d.value}${d.reason.isEmpty ? '' : ' (${d.reason})'}${d.note.isEmpty ? '' : ' "${d.note}"'}'
            ].join('\n')),
            childrenPadding: const EdgeInsets.all(16),
            children: [
              RecordView(p.unique[id]!, sources: p.sourcesOf(id), good: p.highlightInclude, bad: p.highlightExclude),
              const SizedBox(height: 12),
              if (p.canResolve(stage, id, s.me))
                Wrap(spacing: 8, children: [
                  FilledButton(onPressed: () => settle(id, 'include'), child: const Text('Final: include')),
                  OutlinedButton(onPressed: () => settle(id, 'exclude'), child: const Text('Final: exclude')),
                ])
              else
                Text(st.resolvers.contains(s.me)
                    ? 'You voted on this article, so another resolver must decide.'
                    : 'Only the chosen resolvers can settle this.'),
            ],
          ),
        ),
      if (list.length > 100) const Text('Showing the first 100.'),
    ], cite: const ['cochrane4']);
  }
}

class DuplicatesPage extends StatefulWidget {
  final Store s;
  const DuplicatesPage(this.s, {super.key});
  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  List<DupPair>? pairs;
  int _at = -1;

  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = s.project;
    if (_at != p.events.length) {
      pairs = findDuplicates(p);
      _at = p.events.length;
    }
    final list = pairs!, certain = list.where((d) => d.certain).toList();
    final unsure = list.where((d) => !d.certain).toList();
    void merge(DupPair d) => s.send('dup.mark', {'dup': d.b, 'keep': d.a});
    final merged = p.parent.keys.toList();
    return PageBody('Duplicates', '${p.parent.length} removed so far. Merged copies keep all their sources for the PRISMA counts.', [
      if (!s.isAdmin) const Card(child: ListTile(title: Text('Only an admin can merge duplicates. You can review them here.'))),
      if (certain.isNotEmpty)
        Card(
          child: ListTile(
            title: Text('${certain.length} certain matches'),
            subtitle: const Text('Same DOI or PMID, and a matching title.'),
            trailing: FilledButton(
                onPressed: !s.isAdmin
                    ? null
                    : () async {
                        for (final d in certain) {
                          merge(d);
                        }
                      },
                child: const Text('Merge all')),
          ),
        ),
      if (list.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No possible duplicates found.')),
      if (unsure.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('${unsure.length} to check', style: Theme.of(context).textTheme.titleMedium),
        for (final d in unsure.take(20))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
                Text('${d.why}. Titles ${(d.score * 100).round()}% alike.'),
                LayoutBuilder(builder: (_, c) {
                  final w = c.maxWidth > 640 ? (c.maxWidth - 24) / 2 : c.maxWidth;
                  return Wrap(spacing: 24, runSpacing: 16, children: [
                    for (final id in [d.a, d.b])
                      SizedBox(width: w, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.unique[id]!.title, style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text([
                          p.unique[id]!.authors,
                          '${p.unique[id]!.journal} ${p.unique[id]!.year}',
                          'DOI ${p.unique[id]!.doi.isEmpty ? 'missing' : p.unique[id]!.doi}',
                          'PMID ${p.unique[id]!.pmid.isEmpty ? 'missing' : p.unique[id]!.pmid}',
                          'From ${p.sourcesOf(id).join(', ')}',
                        ].join('\n'), style: Theme.of(context).textTheme.bodySmall),
                      ])),
                  ]);
                }),
                if (s.isAdmin)
                  Wrap(spacing: 8, children: [
                    FilledButton(onPressed: () => merge(d), child: const Text('Merge')),
                    OutlinedButton(onPressed: () => s.send('dup.no', {'a': d.a, 'b': d.b}), child: const Text('Not duplicates')),
                  ]),
              ]),
            ),
          ),
      ],
      if (merged.isNotEmpty)
        ExpansionTile(title: Text('Merged records (${merged.length})'), children: [
          for (final id in merged.take(200))
            ListTile(
                title: Text(p.records[id]!.title),
                subtitle: Text('From ${p.records[id]!.source}'),
                trailing: s.isAdmin ? TextButton(onPressed: () => s.send('dup.clear', {'rid': id}), child: const Text('Undo')) : null),
        ]),
    ], cite: const ['cochrane4']);
  }
}
