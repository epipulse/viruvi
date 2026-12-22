import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import '../core/ai.dart';
import '../core/forms.dart';
import '../core/models.dart';
import '../core/report.dart';
import '../core/search.dart';
import '../io/ai_client.dart';
import '../io/disk.dart';
import '../store.dart';
import '../sync.dart';
import 'common.dart';
import 'connect.dart';

/// The user's AI, or a plain message telling them to set it up.
Future<AiClient> aiFor(Store s) async {
  final c = await s.cloud.aiConfig();
  if (!c.ready) throw const FormatException('Set up AI on the AI page first.');
  return AiClient(c);
}

class ProtocolPage extends StatefulWidget {
  final Store s;
  const ProtocolPage(this.s, {super.key});
  @override
  State<ProtocolPage> createState() => _ProtocolPageState();
}

class _ProtocolPageState extends State<ProtocolPage> {
  Store get s => widget.s;
  late final Map<String, String> saved = {...?s.project.docs['protocol']};
  late final text = {
    for (final (k, _, _) in protocolFields)
      k: TextEditingController(text: saved[k] ?? (k == 'title' ? s.project.name : k == 'objective' ? s.project.question : ''))
  };

  void save() {
    s.send('doc', {'doc': 'protocol', 'vals': {for (final e in text.entries) e.key: e.value.text}});
    say(context, 'Protocol saved.');
  }

  @override
  void dispose() {
    for (final t in text.values) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final written = text.values.where((t) => t.text.trim().isNotEmpty).length;
    return PageBody('Protocol', 'Write the plan and register it before screening starts. $written of ${protocolFields.length} sections have text.', [
      if (!s.isAdmin) const Card(child: ListTile(leading: Icon(Icons.lock_outline), title: Text('Only an admin can change the protocol.'))),
      for (final (k, label, hint) in protocolFields)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextField(
                controller: text[k], enabled: s.isAdmin, minLines: 1, maxLines: 12,
                decoration: InputDecoration(labelText: label, helperText: hint.isEmpty ? null : hint, helperMaxLines: 3),
              ),
            ),
            if (s.isAdmin && !const {'title', 'registry', 'dates', 'funding', 'coi', 'amendments'}.contains(k))
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Busy('Draft', () async {
                  final ai = await aiFor(s);
                  final t = '${jsonReply(await ai.ask(protocolPrompt(s.project, label, hint)))['text'] ?? ''}';
                  if (!context.mounted || t.isEmpty) return;
                  if (text[k]!.text.trim().isEmpty || await confirm(context, 'Replace your text?', t, 'Replace')) {
                    setState(() => text[k]!.text = t);
                  }
                }, icon: Icons.auto_awesome),
              ),
          ]),
        ),
      Wrap(spacing: 12, runSpacing: 12, children: [
        if (s.isAdmin) FilledButton(onPressed: save, child: const Text('Save protocol')),
        OutlinedButton(onPressed: () => saveText(context, 'protocol.md', protocolText(s.project)), child: const Text('Export')),
        OutlinedButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: protocolText(s.project)));
              if (context.mounted) say(context, 'Copied. Paste each section into the registry form.');
            },
            child: const Text('Copy all')),
      ]),
      const SizedBox(height: 24),
      Text('Register', style: Theme.of(context).textTheme.titleMedium),
      const Text('These registries do not let Viruvi submit for you. Open one, paste the sections, then record the number above.'),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (final (n, u) in const [('PROSPERO', 'https://www.crd.york.ac.uk/prospero/'), ('OSF', 'https://osf.io/registries')])
          OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new), label: Text('Open $n')),
      ]),
    ], cite: const ['prismaP', 'prismaPee', 'icmrEthics']);
  }
}

class SearchPage extends StatefulWidget {
  final Store s;
  const SearchPage(this.s, {super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  Store get s => widget.s;
  late var concepts = conceptsFrom(s.project.docs['search']?['concepts']);
  int? count;
  int version = 0; // redraws the text boxes after AI fills them

  void save() {
    s.send('doc', {'doc': 'search', 'vals': {'concepts': jsonEncode(concepts)}});
    say(context, 'Search saved.');
  }

  List<String> lines(String t) => [for (final x in t.split('\n')) if (x.trim().isNotEmpty) x.trim()];

  @override
  Widget build(BuildContext context) => PageBody('Search builder',
          'Split the question into ideas. Synonyms within an idea are joined with OR, and ideas with AND.', [
        Wrap(spacing: 12, runSpacing: 12, children: [
          OutlinedButton.icon(onPressed: () => setState(() => concepts.add(Concept('', [], []))), icon: const Icon(Icons.add), label: const Text('Add an idea')),
          Busy('Suggest with AI', () async {
            if (s.project.question.isEmpty) throw const FormatException('Write the review question in Setup first.');
            final ai = await aiFor(s);
            final c = conceptsFrom(jsonEncode(jsonReply(await ai.ask(searchPrompt(s.project.question)))['concepts'] ?? []));
            if (!context.mounted) return;
            if (concepts.isNotEmpty && !await confirm(context, 'Replace your ideas?', c.map((x) => '${x.name}: ${x.terms.join(', ')}').join('\n\n'), 'Replace')) return;
            setState(() {
              concepts = c;
              count = null;
              version++;
            });
          }, icon: Icons.auto_awesome),
        ]),
        const SizedBox(height: 12),
        for (final (i, c) in concepts.indexed)
          Card(
            key: ValueKey('$version-${identityHashCode(c)}'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(spacing: 12, children: [
                Row(children: [
                  Expanded(child: TextFormField(initialValue: c.name, decoration: InputDecoration(labelText: 'Idea ${i + 1}, for example Population'), onChanged: (v) => c.name = v)),
                  IconButton(tooltip: 'Remove this idea', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => concepts.removeAt(i))),
                ]),
                TextFormField(
                    initialValue: c.terms.join('\n'), minLines: 3, maxLines: 10,
                    decoration: const InputDecoration(labelText: 'Words and phrases, one per line', helperText: 'Use * for word endings, for example hypertens*'),
                    onChanged: (v) => setState(() => c.terms = lines(v))),
                TextFormField(
                    initialValue: c.mesh.join('\n'), minLines: 1, maxLines: 6,
                    decoration: const InputDecoration(labelText: 'MeSH headings, one per line'),
                    onChanged: (v) => setState(() => c.mesh = lines(v))),
              ]),
            ),
          ),
        if (concepts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (s.isAdmin) FilledButton(onPressed: save, child: const Text('Save search')),
            Busy('Count in PubMed', () async {
              final q = buildSearch('PubMed', concepts);
              if (q.isEmpty) throw const FormatException('Add some words first.');
              final n = await pubmedCount(q);
              if (mounted) setState(() => count = n);
            }, icon: Icons.numbers),
            if (count != null) Text('$count PubMed records'),
          ]),
          const SizedBox(height: 16),
          for (final db in searchDatabases)
            Card(
              child: ListTile(
                title: Text(db),
                subtitle: SelectableText(buildSearch(db, concepts)),
                trailing: IconButton(
                    tooltip: 'Copy', icon: const Icon(Icons.copy),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: buildSearch(db, concepts)));
                      say(context, 'Copied the $db search.');
                    }),
              ),
            ),
          const Text('Check every search before you run it. Embase uses Emtree headings, which can differ from MeSH. '
              'AI can suggest headings that do not exist. Ask a librarian to review the search if you can.'),
        ],
      ], cite: const ['prismaS', 'cochrane4']);
}

class AiPage extends StatefulWidget {
  final Store s;
  const AiPage(this.s, {super.key});
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  Store get s => widget.s;
  String provider = 'gemini', stage = ta;
  final key = TextEditingController(), host = TextEditingController(), model = TextEditingController();
  final limit = TextEditingController(text: '50');
  List<String> models = [];
  bool running = false, stop = false;
  int done = 0, total = 0;
  String problem = '';

  @override
  void initState() {
    super.initState();
    s.cloud.aiConfig().then((c) {
      if (mounted) {
        setState(() {
          provider = c.provider;
          key.text = c.key;
          host.text = c.host;
          model.text = c.model;
        });
      }
    });
  }

  @override
  void dispose() {
    stop = true;
    super.dispose();
  }

  AiConfig get config => AiConfig(provider, model.text.trim(), key: key.text.trim(), host: host.text.trim().replaceAll(RegExp(r'/+$'), ''));

  List<String> get waiting {
    final p = s.project;
    return [
      for (final id in p.pool(stage))
        if (p.ai[stage]![id] == null && (p.aiMode == 'conflicts' ? p.status(stage, id) == Status.conflict : !p.complete(stage, id))) id
    ];
  }

  Future<void> run() async {
    final ai = await aiFor(s), id = s.openId;
    final ids = waiting.take(int.tryParse(limit.text) ?? 50).toList();
    setState(() {
      running = true;
      stop = false;
      done = 0;
      total = ids.length;
      problem = '';
    });
    var bad = 0;
    for (final rid in ids) {
      if (stop || s.openId != id) break;
      try {
        final r = screenReply(await ai.ask(screenPrompt(s.project, s.project.unique[rid]!)));
        if (stop || s.openId != id) break;
        s.send('ai', {'stage': stage, 'rid': rid, 'value': r.value, 'reason': r.reason, 'model': ai.c.label});
        bad = 0;
      } catch (e) {
        problem = plain(e);
        // One odd reply is skipped; three in a row means something is wrong.
        if (++bad >= 3 || !problem.contains('could not be read')) break;
      }
      if (mounted) setState(() => done++);
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = s.project, t = Theme.of(context).textTheme.titleMedium;
    final acc = aiAccuracy(p, stage);
    return PageBody('AI', 'AI can suggest a decision with a reason. It is never counted as a reviewer and never excludes an article.', [
      Text('Your AI', style: t),
      const Text(isDemo ? 'In this demo the setup is forgotten when you close the page.' : 'This setup stays on this device. Your key is stored encrypted and is never shared with co-authors.'),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'gemini', label: Text('Gemini')), ButtonSegment(value: 'ollama', label: Text('Ollama'))],
            selected: {provider},
            onSelectionChanged: (v) => setState(() {
                  provider = v.first;
                  models = [];
                  model.clear();
                })),
      ),
      const SizedBox(height: 16),
      if (provider == 'gemini') ...[
        TextField(controller: key, obscureText: true, decoration: const InputDecoration(labelText: 'Your Gemini API key')),
        Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication), child: const Text('Get a key from Google AI Studio'))),
        const Card(child: ListTile(leading: Icon(Icons.warning_amber), title: Text('On the free plan, Google may use what you send to improve its products, and people may read it. Do not send unpublished or confidential papers.'))),
      ] else ...[
        TextField(controller: host, decoration: const InputDecoration(labelText: 'Ollama address', helperText: 'Runs on your own computer, so nothing leaves it. From a phone, use the PC address, for example http://192.168.1.5:11434', helperMaxLines: 3)),
      ],
      const SizedBox(height: 12),
      TextField(controller: model, decoration: const InputDecoration(labelText: 'Model')),
      if (models.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in models.take(40)) ChoiceChip(label: Text(m), selected: model.text == m, onSelected: (_) => setState(() => model.text = m)),
          ]),
        ),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 12, children: [
        Busy('Show models', () async {
          final m = await AiClient(config).models();
          if (m.isEmpty) throw const FormatException('No models were found.');
          if (mounted) setState(() => models = m);
        }, icon: Icons.list),
        Busy('Save AI setup', () async {
          await s.cloud.saveAi(config);
          if (context.mounted) say(context, 'AI setup saved on this device.');
        }, icon: Icons.save_outlined, filled: true),
      ]),
      const SizedBox(height: 28),
      Text('When suggestions are shown', style: t),
      RadioGroup<String>(
        groupValue: p.aiMode,
        onChanged: (v) {
          if (s.isAdmin && v != null) s.send('project', {'aiMode': v});
        },
        child: Column(children: [
          for (final (v, l, h) in const [
            ('off', 'Never', 'No AI in screening.'),
            ('conflicts', 'Only when settling conflicts', 'Recommended. Reviewers stay independent of the AI.'),
            ('before', 'Before reviewers vote', 'Faster, but the AI can influence both reviewers. Report this in your methods.'),
          ])
            RadioListTile<String>(value: v, enabled: s.isAdmin, contentPadding: EdgeInsets.zero, title: Text(l), subtitle: Text(h)),
        ]),
      ),
      if (s.isAdmin && p.aiMode != 'off') ...[
        const SizedBox(height: 20),
        Text('Get suggestions', style: t),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: StagePicker(stage, (v) => setState(() => stage = v))),
        const SizedBox(height: 12),
        Text('${waiting.length} ${p.aiMode == 'conflicts' ? 'conflicts' : 'articles'} have no suggestion. Titles and abstracts are sent to your chosen AI.'),
        const SizedBox(height: 12),
        if (running) ...[
          LinearProgressIndicator(value: total == 0 ? null : done / total),
          const SizedBox(height: 8),
          Text('$done of $total done. Keep this page open.'),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => stop = true, child: const Text('Stop'))),
        ] else
          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(width: 160, child: TextField(controller: limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'How many now'))),
            Busy('Get suggestions', waiting.isEmpty ? null : run, icon: Icons.auto_awesome, filled: true),
          ]),
        if (problem.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(problem)),
      ],
      if (s.isAdmin && acc.n > 0) ...[
        const SizedBox(height: 20),
        Text('Compared with your team', style: t),
        Text('${acc.n} articles have both an AI suggestion and a final decision. The team included ${acc.tp + acc.fn}, and the AI would have wrongly excluded ${acc.fn} of them. '
            'The team excluded ${acc.tn + acc.fp}, and the AI agreed on ${acc.tn}.'),
      ],
    ], cite: const ['aiPosition', 'geminiTerms']);
  }
}
