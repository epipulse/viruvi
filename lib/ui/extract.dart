import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/ai.dart';
import '../core/forms.dart';
import '../core/meta.dart';
import '../core/models.dart';
import '../core/project.dart';
import '../core/report.dart';
import '../io/platform.dart';
import '../store.dart';
import 'common.dart';
import 'connect.dart';
import 'plan.dart';

/// Add and open the PDF of an article.
class PdfButtons extends StatelessWidget {
  final Store s;
  final String rid;
  const PdfButtons(this.s, this.rid, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project, r = p.rec(rid), link = p.pdf[rid];
    return Wrap(spacing: 8, runSpacing: 8, children: [
      Busy(link == null ? 'Add PDF' : 'Replace PDF', () async {
        final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
        if (f == null) return;
        await s.cloud.attachPdf(rid, Uint8List.fromList(await f.readAsBytes()));
      }, icon: Icons.upload_file),
      if (link != null)
        Busy('Open PDF', () async {
          final id = s.openId!;
          if (await s.cloud.getPdf(rid) != null) {
            final path = await s.disk.pdfPath(id, rid);
            if (path != null) return openPdf(path);
          }
          final u = Uri.tryParse(link);
          if (u == null || !const {'http', 'https'}.contains(u.scheme)) {
            throw const FormatException('This PDF is on another device. Connect to the PC over Wi-Fi, or ask the person who added it.');
          }
          await launchUrl(u, mode: LaunchMode.externalApplication);
        }, icon: Icons.picture_as_pdf_outlined),
      if (r.doi.isNotEmpty)
        OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse('https://doi.org/${Uri.encodeComponent(r.doi)}'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new), label: const Text('Open DOI page')),
    ]);
  }
}

String keyLabel(Project p, String key) {
  if (key == 'robtool') return 'Risk of bias tool';
  final x = key.split(':');
  return switch (x.first) {
    'f' => p.form.where((f) => f.id == x[1]).firstOrNull?.label ?? x[1],
    'o' => '${p.outcomes[x[1]]?.name ?? 'Removed outcome'}: ${p.outcomes[x[1]]?.inputs.where((i) => i.$1 == x[2]).firstOrNull?.$2 ?? x[2]}',
    'r' || 'rs' => '${robTools[x[1]]?.name}: ${robTools[x[1]]?.domains[int.parse(x[2])]}',
    _ => key,
  };
}

class ExtractPage extends StatefulWidget {
  final Store s;
  const ExtractPage(this.s, {super.key});
  @override
  State<ExtractPage> createState() => _ExtractPageState();
}

class _ExtractPageState extends State<ExtractPage> {
  Store get s => widget.s;
  Project get p => s.project;
  String? open;

  Future<void> editForm() async {
    final t = TextEditingController(text: p.form.map((f) => f.options.isEmpty ? f.label : '${f.label} | ${f.options.join(', ')}').join('\n'));
    var n = p.extractors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Extraction form'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
                const Text('One field per line. For a list of choices, add them after |, for example: Setting | Hospital, Community'),
                TextField(controller: t, minLines: 8, maxLines: 16),
                const Text('People who extract each study'),
                SegmentedButton<int>(segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2'))], selected: {n}, onSelectionChanged: (v) => set(() => n = v.first)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final old = {for (final f in p.form) f.label: f.id};
    s.send('form', {
      'fields': [
        for (final l in t.text.split('\n'))
          if (l.trim().isNotEmpty)
            () {
              final x = l.split('|'), label = x.first.trim();
              return FormItem(old[label] ?? newId(), label, x.length < 2 ? const [] : [for (final o in x[1].split(',')) if (o.trim().isNotEmpty) o.trim()]).toJson();
            }()
      ]
    });
    if (n != p.extractors) s.send('project', {'extractors': n});
  }

  String stateOf(String id) {
    if (p.manual.containsKey(id)) return 'Entered directly on the Analysis page';
    if (p.extractionComplete(id)) {
      final d = p.disputed(id).length;
      return d == 0 ? 'Complete' : '$d differences to settle';
    }
    final mine = p.extractDone[id]?.contains(s.me) ?? false;
    return '${p.extractDone[id]?.length ?? 0} of ${p.extractors} finished${mine ? ', including you' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final list = p.includedStudies;
    if (open != null && list.contains(open)) {
      return ExtractForm(s, open!, () => setState(() => open = null), key: ValueKey('$open${p.extractionComplete(open!)}'));
    }
    return PageBody('Extract and assess', 'Collect data and judge risk of bias for each included study. ${p.extractors == 1 ? 'One person extracts' : 'Two people extract separately'}, then differences are settled.', [
      Wrap(spacing: 12, runSpacing: 12, children: [
        if (s.isAdmin) OutlinedButton.icon(onPressed: editForm, icon: const Icon(Icons.edit_outlined), label: const Text('Edit form')),
        OutlinedButton.icon(onPressed: list.isEmpty ? null : () => saveText(context, 'extracted_data.csv', extractionCsv(p)), icon: const Icon(Icons.table_view), label: const Text('Export agreed data (CSV)')),
      ]),
      const SizedBox(height: 8),
      const Text('Add your outcomes on the Analysis page first, so their numbers appear in the form.'),
      const SizedBox(height: 12),
      if (list.isEmpty) const Text('No studies are included yet. Finish full-text screening, or import studies that are already included.'),
      for (final id in list)
        Card(
          child: ListTile(
            title: Text(p.rec(id).title), subtitle: Text('${studyLabel(p, id)}  ·  ${stateOf(id)}'),
            trailing: p.manual.containsKey(id) ? null : const Icon(Icons.chevron_right),
            onTap: p.manual.containsKey(id) ? null : () => setState(() => open = id),
          ),
        ),
    ], cite: const ['cochrane5', 'rob2', 'robinsI']);
  }
}

class ExtractForm extends StatefulWidget {
  final Store s;
  final String rid;
  final VoidCallback back;
  const ExtractForm(this.s, this.rid, this.back, {super.key});
  @override
  State<ExtractForm> createState() => _ExtractFormState();
}

class _ExtractFormState extends State<ExtractForm> {
  Store get s => widget.s;
  Project get p => s.project;
  String get rid => widget.rid;
  late final vals = <String, String>{...?p.extracts[rid]?[s.me]};
  final boxes = <String, TextEditingController>{};
  final hints = <String, String>{};

  TextEditingController box(String k) => boxes.putIfAbsent(k, () => TextEditingController(text: vals[k] ?? ''));

  @override
  void dispose() {
    for (final b in boxes.values) {
      b.dispose();
    }
    super.dispose();
  }

  void save({bool? done}) {
    for (final e in boxes.entries) {
      vals[e.key] = e.value.text.trim();
    }
    s.send('extract', {'rid': rid, 'vals': vals, 'done': ?done});
  }

  Widget choice(String k, String label, List<String> options) => DropdownMenu<String>(
        key: ValueKey('$k${vals[k]}'), width: 320, label: Text(label), initialSelection: vals[k],
        dropdownMenuEntries: [const DropdownMenuEntry(value: '', label: 'Not chosen'), for (final o in options) DropdownMenuEntry(value: o, label: o)],
        onSelected: (v) => setState(() => vals[k] = v ?? ''),
      );

  Widget field(String k, String label, {int lines = 1, bool number = false}) => TextField(
        controller: box(k), minLines: lines, maxLines: number ? 1 : 8,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
        decoration: InputDecoration(labelText: label, helperText: hints[k], helperMaxLines: 4),
      );

  Future<void> fill({required bool paste}) async {
    final ai = await aiFor(s);
    final want = [
      for (final f in p.form) ('f:${f.id}', f.options.isEmpty ? f.label : '${f.label} (one of: ${f.options.join(', ')})'),
      for (final o in p.outcomes.values) for (final (i, l) in o.inputs) (o.key(i), '${o.name}: $l'),
    ];
    String reply;
    if (paste) {
      if (!mounted) return;
      final t = TextEditingController();
      final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
                title: const Text('Paste the article text'),
                content: SizedBox(width: 560, child: TextField(controller: t, minLines: 8, maxLines: 16)),
                actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Read it'))],
              ));
      if (ok != true || t.text.trim().isEmpty) return;
      reply = await ai.ask('${extractPrompt(want)}\n<article>\n${t.text}\n</article>');
    } else {
      final pdf = await s.cloud.getPdf(rid);
      if (pdf == null) throw const FormatException('Add the PDF on this device first.');
      reply = await ai.ask(extractPrompt(want), pdf: pdf);
    }
    final got = jsonReply(reply)['values'];
    if (got is! Map || !mounted) return;
    var n = 0;
    for (final (k, _) in want) {
      final v = got[k], x = v is Map ? '${v['value'] ?? ''}'.trim() : '';
      // Never replaces something the person already typed.
      if (x.isEmpty || (boxes[k]?.text ?? vals[k] ?? '').isNotEmpty) continue;
      final f = p.form.where((f) => 'f:${f.id}' == k).firstOrNull;
      if (f != null && f.options.isNotEmpty) {
        final m = f.options.where((o) => o.toLowerCase() == x.toLowerCase()).firstOrNull;
        if (m == null) continue;
        vals[k] = m;
      } else {
        box(k).text = x;
      }
      hints[k] = 'AI: "${(v as Map)['quote'] ?? ''}" page ${v['page'] ?? '?'}. Check it in the article.';
      n++;
    }
    setState(() {});
    if (mounted) say(context, '$n fields filled. Check each one against the article before you finish.');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.titleMedium, r = p.rec(rid);
    final head = [
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: widget.back, icon: const Icon(Icons.arrow_back), label: const Text('All studies'))),
      PdfButtons(s, rid),
      const SizedBox(height: 16),
    ];
    if (p.extractionComplete(rid)) return compare(head);
    final done = p.extractDone[rid]?.contains(s.me) ?? false;
    if (done) {
      return PageBody(r.title, 'You have finished this study. The other person\'s answers appear when they finish.', [
        ...head,
        Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => s.send('extract', {'rid': rid, 'vals': {}, 'done': false}), child: const Text('Change my answers'))),
      ]);
    }
    final tool = robTools[vals['robtool']];
    return PageBody(r.title, '${studyLabel(p, rid)}. Your answers stay private until ${p.extractors == 1 ? 'you finish' : 'both people finish'}.', [
      ...head,
      Wrap(spacing: 8, runSpacing: 8, children: [
        Busy('Fill from the PDF with AI', () => fill(paste: false), icon: Icons.auto_awesome),
        Busy('Fill from pasted text', () => fill(paste: true), icon: Icons.content_paste),
      ]),
      const SizedBox(height: 20),
      Text('Study details', style: t),
      const SizedBox(height: 12),
      for (final f in p.form)
        Padding(padding: const EdgeInsets.only(bottom: 14), child: Align(alignment: Alignment.centerLeft, child: f.options.isEmpty ? field('f:${f.id}', f.label) : choice('f:${f.id}', f.label, f.options))),
      for (final o in p.outcomes.values) ...[
        const SizedBox(height: 12),
        Text(o.name, style: t),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 14, children: [for (final (i, l) in o.inputs) SizedBox(width: 230, child: field(o.key(i), l, number: true))]),
      ],
      const SizedBox(height: 24),
      Text('Risk of bias', style: t),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: DropdownMenu<String>(
          width: 320, label: const Text('Tool'), initialSelection: vals['robtool'],
          dropdownMenuEntries: [for (final e in robTools.entries) DropdownMenuEntry(value: e.key, label: '${e.value.name}: ${e.value.use}')],
          onSelected: (v) => setState(() => vals['robtool'] = v ?? ''),
        ),
      ),
      if (tool != null) ...[
        Align(alignment: Alignment.centerLeft, child: Cite([tool.cite])),
        const Text('Use the signalling questions in the official tool, then record each judgement here.'),
        const SizedBox(height: 12),
        for (final (i, d) in tool.domains.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(spacing: 12, runSpacing: 12, children: [
              choice('r:${vals['robtool']}:$i', d, tool.levels),
              SizedBox(width: 420, child: field('rs:${vals['robtool']}:$i', 'Support for this judgement')),
            ]),
          ),
        if (vals['robtool'] == 'rob2')
          if (rob2Overall([for (var i = 0; i < 5; i++) vals['r:rob2:$i']]) case final x?)
            Text('Overall is at least "$x" by the RoB 2 rule. Several domains with some concerns can also make it High.'),
      ],
      const SizedBox(height: 20),
      Wrap(spacing: 12, runSpacing: 12, children: [
        OutlinedButton(
            onPressed: () {
              save();
              say(context, 'Saved. You can continue later.');
            },
            child: const Text('Save for later')),
        FilledButton(
            onPressed: () async {
              if (await confirm(context, 'Finish this study?', p.extractors == 1 ? 'Your answers will be used in the analysis.' : 'When both people finish, the answers are compared and can only be changed by settling differences.', 'Finish')) {
                save(done: true);
              }
            },
            child: const Text('Finish')),
      ]),
    ], cite: const ['cochrane5']);
  }

  Widget compare(List<Widget> head) {
    final who = p.extractDone[rid]!.toList(), bad = p.disputed(rid), can = p.canSettle(s.me);
    final keys = {for (final a in who) ...?p.extracts[rid]?[a]?.keys}.where((k) => !k.startsWith('rs:')).toList();
    return PageBody(p.rec(rid).title, bad.isEmpty ? 'All answers are agreed.' : '${bad.length} answers differ. ${can ? 'Choose or type the right one.' : 'An admin or conflict resolver settles them.'}', [
      ...head,
      for (final k in bad)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              Text(keyLabel(p, k), style: Theme.of(context).textTheme.titleSmall),
              for (final a in who)
                Row(children: [
                  Expanded(child: Text('${p.authors[a]?.name}: ${p.extracts[rid]?[a]?[k] ?? 'not answered'}')),
                  if (can && p.extracts[rid]?[a]?[k] != null)
                    TextButton(onPressed: () => s.send('settle', {'rid': rid, 'vals': {k: p.extracts[rid]![a]![k]}}), child: const Text('Use this')),
                ]),
              if (can)
                TextButton(
                    onPressed: () async {
                      final t = await askText(context, keyLabel(p, k), label: 'Agreed answer');
                      if (t != null && t.isNotEmpty) s.send('settle', {'rid': rid, 'vals': {k: t}});
                    },
                    child: const Text('Type another answer')),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      for (final k in keys)
        if (!bad.contains(k)) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(keyLabel(p, k)), subtitle: Text(p.agreed(rid, k) ?? '–')),
      if (s.isAdmin)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
              onPressed: () async {
                if (await confirm(context, 'Reopen this study?', 'Extractors can change their answers again. Settled answers are cleared.', 'Reopen')) s.send('reopen', {'rid': rid});
              },
              child: const Text('Reopen extraction')),
        ),
    ]);
  }
}
