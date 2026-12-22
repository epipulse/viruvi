import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/models.dart';

class RefItem {
  final String key, citation, url, use;
  RefItem(this.key, this.citation, this.url, this.use);
}

/// References shown in the app, read from assets/references.json.
class Refs {
  static Map<String, RefItem> all = {};
  static Future<void> load() async {
    final j = jsonDecode(await rootBundle.loadString('assets/references.json'));
    all = {
      for (final r in j)
        r['key']: RefItem(r['key'], r['citation'], r['url'], r['use'])
    };
  }

  static int number(String key) => all.keys.toList().indexOf(key) + 1;
}

class RefTile extends StatelessWidget {
  final RefItem r;
  const RefTile(this.r, {super.key});
  @override
  Widget build(BuildContext context) => ListTile(
        leading: Text('${Refs.number(r.key)}'),
        title: SelectableText(r.citation),
        subtitle: Text(r.use),
        trailing: IconButton(
          tooltip: 'Open source',
          icon: const Icon(Icons.open_in_new),
          onPressed: () => launchUrl(Uri.parse(r.url),
              mode: LaunchMode.externalApplication),
        ),
      );
}

/// A small numbered citation. Tap to see the full references.
class Cite extends StatelessWidget {
  final List<String> keys;
  const Cite(this.keys, {super.key});
  @override
  Widget build(BuildContext context) {
    final items = [for (final k in keys) if (Refs.all[k] != null) Refs.all[k]!];
    if (items.isEmpty) return const SizedBox.shrink();
    return TextButton.icon(
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
      icon: const Icon(Icons.menu_book_outlined, size: 16),
      label: Text('Ref ${items.map((r) => Refs.number(r.key)).join(', ')}'),
      onPressed: () => showDialog(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('References'),
          content: SizedBox(
            width: 620,
            child: ListView(
                shrinkWrap: true, children: [for (final r in items) RefTile(r)]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))
          ],
        ),
      ),
    );
  }
}

/// Standard page: title, one-line help, citation, content.
class PageBody extends StatelessWidget {
  final String title, help;
  final List<String> cite;
  final List<Widget> children;
  const PageBody(this.title, this.help, this.children,
      {super.key, this.cite = const []});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(help),
            Align(alignment: Alignment.centerLeft, child: Cite(cite)),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );
}

void say(BuildContext c, String msg) => ScaffoldMessenger.of(c)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(msg)));

Future<({String name, String text})?> pickText() async {
  // Any type is allowed because Android hides files with unusual extensions.
  final f = await FilePicker.pickFile();
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes); // older reference managers
  }
  return (name: f.name, text: text);
}

Future<void> saveText(BuildContext c, String name, String text) async {
  try {
    final path = await FilePicker.saveFile(
        fileName: name, bytes: Uint8List.fromList(utf8.encode(text)));
    if (c.mounted && path != null) say(c, 'Saved $name');
  } catch (e) {
    if (c.mounted) say(c, 'The file could not be saved: $e');
  }
}

Future<bool> confirm(BuildContext c, String title, String body, String ok) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ok)),
        ],
      ),
    ) ??
    false;

Future<String?> askText(BuildContext c, String title, {String initial = '', String label = ''}) {
  final t = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
          controller: t, autofocus: true,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(d, v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, t.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

/// Title, details and abstract with highlighted keywords.
class RecordView extends StatelessWidget {
  final Rec r;
  final Set<String> sources;
  final List<String> good, bad;
  const RecordView(this.r,
      {super.key, this.sources = const {}, this.good = const [], this.bad = const []});

  TextSpan _mark(String text, ColorScheme cs) {
    final words = [...good, ...bad].where((w) => w.trim().isNotEmpty).toList();
    if (words.isEmpty) return TextSpan(text: text);
    final re = RegExp(words.map(RegExp.escape).join('|'), caseSensitive: false);
    final out = <TextSpan>[];
    var i = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > i) out.add(TextSpan(text: text.substring(i, m.start)));
      final g = good.any((w) => w.toLowerCase() == m[0]!.toLowerCase());
      out.add(TextSpan(
          text: m[0],
          style: TextStyle(
              fontWeight: FontWeight.w600,
              decoration: g ? null : TextDecoration.underline,
              backgroundColor: g ? cs.primaryContainer : cs.errorContainer,
              color: g ? cs.onPrimaryContainer : cs.onErrorContainer)));
      i = m.end;
    }
    out.add(TextSpan(text: text.substring(i)));
    return TextSpan(children: out);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), cs = t.colorScheme;
    final meta = [
      if (r.authors.isNotEmpty)
        r.authors.length > 160 ? '${r.authors.substring(0, 160)}…' : r.authors,
      [r.journal, r.year].where((x) => x.isNotEmpty).join(', '),
      [
        if (r.doi.isNotEmpty) 'DOI ${r.doi}',
        if (r.pmid.isNotEmpty) 'PMID ${r.pmid}',
        if (sources.isNotEmpty) 'Found in ${sources.join(', ')}',
      ].join('  ·  '),
    ].where((x) => x.isNotEmpty);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(_mark(r.title, cs), style: t.textTheme.titleLarge),
      const SizedBox(height: 8),
      for (final m in meta)
        Text(m, style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 12),
      Text.rich(
          r.abstract_.isEmpty
              ? const TextSpan(text: 'No abstract was supplied for this article.')
              : _mark(r.abstract_, cs),
          style: t.textTheme.bodyLarge?.copyWith(height: 1.5)),
      if (r.keywords.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Keywords: ${r.keywords.join('; ')}', style: t.textTheme.bodySmall),
      ],
    ]);
  }
}

class StagePicker extends StatelessWidget {
  final String value;
  final void Function(String) onChanged;
  const StagePicker(this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: ta, label: Text('Title and abstract')),
          ButtonSegment(value: ft, label: Text('Full text')),
        ],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}
