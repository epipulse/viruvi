import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/exporters.dart';
import '../core/guide.dart';
import '../core/models.dart';
import '../core/stats.dart';
import '../store.dart';
import 'common.dart';

class Overview extends StatelessWidget {
  final Store s;
  final void Function(String) go;
  const Overview(this.s, this.go, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project;
    final c = PrismaCounts(p);
    String left(String stage) => '${p.queue(stage, s.me).length} waiting for you, '
        '${p.assignedCount(stage, s.me)} assigned to you';
    return PageBody(p.name, p.question.isEmpty ? 'No review question entered yet.' : p.question, [
      if (s.isAdmin && p.records.isEmpty)
        Card(child: ListTile(leading: const Icon(Icons.arrow_forward), title: const Text('Next: import your search results'), onTap: () => go('Import'))),
      if (s.isAdmin && p.records.isNotEmpty && p.stages[ta]!.assigned.isEmpty)
        Card(child: ListTile(leading: const Icon(Icons.arrow_forward), title: const Text('Next: check duplicates, then assign articles'), onTap: () => go('Duplicates'))),
      for (final st in [ta, ft])
        Card(
          child: ListTile(
            title: Text(stageName[st]!),
            subtitle: Text('${left(st)}. ${p.conflicts(st).length} conflicts.'),
            trailing: FilledButton(onPressed: () => go('Screen'), child: const Text('Screen')),
          ),
        ),
      Card(
        child: ListTile(
          title: Text('${p.records.length} records, ${c.duplicates} duplicates removed'),
          subtitle: Text('${c.screened} unique articles, ${c.excludedTa} excluded on title and abstract, ${c.studies} studies included'),
        ),
      ),
      const SizedBox(height: 16),
      Text('Share with your co-authors', style: Theme.of(context).textTheme.titleMedium),
      const Text('Save a share file to a shared Drive folder. When a co-author sends theirs back, combine it here. Nothing is overwritten. '
          'The file contains every vote, so opening it outside the app would reveal them.'),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        OutlinedButton.icon(
            onPressed: () => saveText(context, '${p.name.replaceAll(RegExp(r'[^\w -]'), '')} - ${s.author!.name}.srma', s.shareText()),
            icon: const Icon(Icons.ios_share), label: const Text('Save share file')),
        OutlinedButton.icon(
            onPressed: () async {
              final f = await pickText();
              if (f == null) return;
              String m;
              try {
                m = '${await s.receive(f.text)} new changes added.';
              } catch (e) {
                m = e is FormatException ? e.message : '$e';
              }
              if (context.mounted) say(context, m);
            },
            icon: const Icon(Icons.merge), label: const Text('Combine a share file')),
        if (s.isAdmin)
          OutlinedButton.icon(
              onPressed: () => saveText(context, 'decisions.csv', decisionsCsv(p)),
              icon: const Icon(Icons.table_view), label: const Text('Export all decisions (CSV)')),
      ]),
    ]);
  }
}

class AgreementPage extends StatelessWidget {
  final Store s;
  const AgreementPage(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project;
    String n(String id) => p.authors[id]?.name ?? 'Unknown';
    return PageBody('Agreement', 'How often reviewers agreed before conflicts were discussed. Maybe is counted as include.', [
      for (final st in [ta, ft]) ...[
        Text(stageName[st]!, style: Theme.of(context).textTheme.titleMedium),
        if (agreement(p, st).isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No article has two completed votes yet.')),
        for (final a in agreement(p, st))
          Card(
            child: ListTile(
              title: Text('${n(a.a)} and ${n(a.b)}'),
              subtitle: Text('${a.n} articles, ${a.percent.toStringAsFixed(1)}% agreement'
                  '${a.kappa == null ? '. Kappa cannot be calculated because all votes were the same.' : a.kappa! < .5 ? '. Below the 0.5 recommended by ICMR: discuss the criteria together.' : ''}'),
              trailing: Text(a.kappa == null ? '–' : 'κ ${a.kappa!.toStringAsFixed(2)}\n${a.label}', textAlign: TextAlign.end),
            ),
          ),
        const SizedBox(height: 16),
      ],
      Text('Batch sign-off', style: Theme.of(context).textTheme.titleMedium),
      const Text('Authors confirm when they have finished their assigned articles.'),
      const SizedBox(height: 8),
      for (final a in p.activeAuthors)
        for (final st in [ta, ft])
          if (p.assignedCount(st, a.id) > 0)
            ListTile(
              leading: Icon(p.stages[st]!.signoffs[a.id] != null ? Icons.verified_outlined : Icons.hourglass_empty),
              title: Text('${a.name}: ${stageName[st]}'),
              subtitle: Text('${p.decidedCount(st, a.id)} of ${p.assignedCount(st, a.id)} done'
                  '${p.stages[st]!.signoffs[a.id] == null ? '' : ', signed off ${DateTime.fromMillisecondsSinceEpoch(p.stages[st]!.signoffs[a.id]!).toString().substring(0, 16)}'}'),
              trailing: a.id == s.me && p.queue(st, a.id).isEmpty && p.stages[st]!.signoffs[a.id] == null
                  ? FilledButton(onPressed: () => s.send('signoff', {'stage': st}), child: const Text('Sign off'))
                  : null,
            ),
    ], cite: const ['cohen1960', 'landis1977', 'mchugh2012', 'icmrGuide']);
  }
}

class PrismaPage extends StatelessWidget {
  final Store s;
  const PrismaPage(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project, c = PrismaCounts(p), svg = prismaSvg(c);
    final inc = [for (final id in p.pool(ft)) if (p.status(ft, id) == Status.include) id];
    return PageBody('PRISMA flow diagram', 'Counts come from your records and update as you work.', [
      if (!c.finished) const Card(child: ListTile(leading: Icon(Icons.hourglass_empty), title: Text('Screening is not finished, so these numbers will change.'))),
      if (c.other > 0)
        const Card(child: ListTile(leading: Icon(Icons.info_outline), title: Text('You have records from other sources. PRISMA also offers a template that shows these in a separate column.'))),
      Wrap(spacing: 12, runSpacing: 12, children: [
        FilledButton.icon(onPressed: () => saveText(context, 'prisma_flow.svg', svg), icon: const Icon(Icons.download), label: const Text('Save diagram (SVG)')),
        OutlinedButton(onPressed: inc.isEmpty ? null : () => saveText(context, 'included.ris', toRis(p, inc)), child: Text('Export ${inc.length} included (RIS)')),
      ]),
      const SizedBox(height: 16),
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topLeft, child: SvgPicture.string(svg)),
    ], cite: const ['prisma2020']);
  }
}

class GuidePage extends StatelessWidget {
  const GuidePage({super.key});
  @override
  Widget build(BuildContext context) => PageBody('Guide',
          'Every step of a systematic review: why it matters, how to do it here, and which PRISMA 2020 item it supports.', [
        for (final g in guide)
          Card(
            child: ExpansionTile(
              title: Text(g.title),
              subtitle: g.ready ? null : const Text('Not in the app yet'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: [
                Text(g.what),
                const SizedBox(height: 8),
                Text(g.how),
                const SizedBox(height: 8),
                Text('PRISMA 2020: ${g.prisma}', style: Theme.of(context).textTheme.bodySmall),
                Cite(g.cite),
              ],
            ),
          ),
        const Card(
          child: ListTile(
            title: Text('Screening controls'),
            subtitle: Text('Keyboard: I include, E exclude, M maybe, U undo, L label, N note. In full text, 1 to 9 excludes with that reason.\n'
                'Touch: swipe the article right to include or left to exclude. Swipe up on the button bar for maybe.'),
          ),
        ),
      ]);
}

class ReferencesPage extends StatelessWidget {
  const ReferencesPage({super.key});
  @override
  Widget build(BuildContext context) => PageBody('References',
      'The guidance and methods this app is based on. Numbers match the "Ref" links on each page.',
      [for (final r in Refs.all.values) RefTile(r)]);
}
