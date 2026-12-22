import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/exporters.dart';
import '../core/models.dart';
import '../core/team.dart';
import '../io/disk.dart';
import '../io/platform.dart';
import '../store.dart';
import '../sync.dart';
import 'common.dart';

/// Runs [f], shows any problem in plain words, and blocks double taps.
class Busy extends StatefulWidget {
  final String label;
  final IconData? icon;
  final Future<void> Function()? run;
  final bool filled;
  const Busy(this.label, this.run, {super.key, this.icon, this.filled = false});
  @override
  State<Busy> createState() => _BusyState();
}

class _BusyState extends State<Busy> {
  bool on = false;
  @override
  Widget build(BuildContext context) {
    final go = widget.run == null || on
        ? null
        : () async {
            final m = ScaffoldMessenger.of(context);
            setState(() => on = true);
            try {
              await widget.run!();
            } catch (e) {
              m
                ..clearSnackBars()
                ..showSnackBar(SnackBar(content: Text(plain(e)), duration: const Duration(seconds: 8)));
            }
            if (mounted) setState(() => on = false);
          };
    final icon = on
        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(widget.icon ?? Icons.arrow_forward, size: 18);
    return widget.filled
        ? FilledButton.icon(onPressed: go, icon: icon, label: Text(widget.label))
        : OutlinedButton.icon(onPressed: go, icon: icon, label: Text(widget.label));
  }
}

/// Asks for the PC's address and pairing code.
Future<void> joinWifiDialog(BuildContext context, Store s) async {
  final a = TextEditingController(), c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Connect to the PC'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
            const Text('On the PC, open the review, go to Share and choose Start Wi-Fi sharing. Type what it shows here.'),
            TextField(controller: a, decoration: const InputDecoration(labelText: 'PC address, for example 192.168.1.5:8787')),
            TextField(controller: c, decoration: const InputDecoration(labelText: 'Pairing code'), textCapitalization: TextCapitalization.characters),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Connect')),
      ],
    ),
  );
  if (ok == true) await s.cloud.joinWifi(a.text, c.text);
}

String when(DateTime t) => t.toString().substring(0, 16);

class SharePage extends StatelessWidget {
  final Store s;
  const SharePage(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = s.cloud, p = s.project, title = Theme.of(context).textTheme.titleMedium;
    final others = [for (final a in p.activeAuthors) if (a.id != s.me && a.email.isNotEmpty) a];
    return PageBody('Share', 'How decisions travel between authors. Every way combines changes, so nobody\'s work is overwritten.', [
      if (c.status.isNotEmpty)
        Card(child: ListTile(leading: const Icon(Icons.sync_problem), title: Text(c.status))),
      if (c.lastSync != null)
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.cloud_done_outlined), title: Text('Last synced ${when(c.lastSync!)}')),
      Text('Google Sheet', style: title),
      const Text('Best for teams in different places. The review lives in the admin\'s own Google Drive. Each vote is added to the Sheet, and everyone\'s app reads it about every 45 seconds.'),
      const SizedBox(height: 12),
      if (isDemo)
        const Text('Google and Wi-Fi sharing work in the Windows and Android apps, not in this demo.')
      else if (!c.auth.available)
        const Text('Google sign-in is not included in this build.')
      else
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (!c.signedIn)
            Busy('Sign in with Google', c.signIn, icon: Icons.login, filled: true)
          else ...[
            Text('Signed in as ${c.email}'),
            TextButton(onPressed: c.signOut, child: const Text('Sign out')),
          ],
          if (c.signedIn && p.sheetId.isEmpty && s.isAdmin) Busy('Create the Google Sheet', c.createSheet, icon: Icons.add_to_drive, filled: true),
          if (p.sheetId.isNotEmpty) ...[
            if (c.signedIn) Busy('Sync now', c.sync, icon: Icons.sync),
            OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://docs.google.com/spreadsheets/d/${p.sheetId}'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.table_chart_outlined), label: const Text('Open the Sheet')),
            if (c.signedIn && s.isAdmin && others.isNotEmpty)
              Busy('Share with ${others.length} co-author${others.length == 1 ? '' : 's'}', () async {
                if (!await confirm(context, 'Share the review?',
                    'Google will email these people and give them edit access to the review folder:\n\n${others.map((a) => '${a.name}: ${a.email}').join('\n')}', 'Share')) {
                  return;
                }
                final bad = await c.shareWith(others);
                if (context.mounted) say(context, bad.isEmpty ? 'Shared. Ask them to choose Join from Google Drive.' : bad.entries.map((e) => '${e.key}: ${e.value}').join('\n'));
              }, icon: Icons.person_add_alt),
            if (c.signedIn && c.status.isNotEmpty) Busy('Choose the Sheet again', c.repairAccess, icon: Icons.key),
          ],
        ]),
      if (!isDemo && p.sheetId.isEmpty && !s.isAdmin) const Text('The admin has not created the Sheet yet.'),
      if (s.isAdmin && p.activeAuthors.any((a) => a.id != s.me && a.email.isEmpty))
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Some authors have no Gmail address. Add it in Authors so they can be invited and recognised.')),
      const SizedBox(height: 8),
      const Text('The Sheet has a readable tab for each stage, with one row per article. Votes in the Log tab are scrambled, but this is not strong protection, so ask reviewers not to try to read them.'),
      const SizedBox(height: 28),
      Text('Wi-Fi', style: title),
      const Text('For people in the same room, without Google. The PC keeps the review and the PDFs. Phones connect to it and also keep their own copy of the articles.'),
      const SizedBox(height: 12),
      if (c.hosting) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              const Text('Address (try each one if there are several)'),
              for (final a in c.hostAddresses) SelectableText(a, style: Theme.of(context).textTheme.titleLarge),
              const Text('Pairing code'),
              SelectableText(c.hostCode, style: Theme.of(context).textTheme.titleLarge),
              const Text('Keep this review open. If Windows asks, allow Viruvi on private networks.'),
            ]),
          ),
        ),
        Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
                onPressed: () async {
                  await c.stopHost();
                  s.changed();
                },
                child: const Text('Stop sharing'))),
      ] else
        Wrap(spacing: 12, runSpacing: 12, children: [
          if (canHostWifi) Busy('Start Wi-Fi sharing', c.startHost, icon: Icons.wifi),
          if (!isDemo && c.lan == null) Busy('Connect to a PC', () => joinWifiDialog(context, s), icon: Icons.wifi_find),
          if (c.lan != null) ...[Text('Connected to ${c.lan!.url.host}'), Busy('Sync now', c.sync, icon: Icons.sync)],
        ]),
      const SizedBox(height: 28),
      Text('Share file', style: title),
      const Text('Works with anything, including email. Send the file, and combine the one you get back. It contains every vote in readable form.'),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 12, children: [
        OutlinedButton.icon(
            onPressed: () => saveText(context, '${p.name.replaceAll(RegExp(r'[^\w -]'), '')} - ${s.author!.name}.srma', s.shareText()),
            icon: const Icon(Icons.ios_share), label: const Text('Save share file')),
        Busy('Combine a share file', () async {
          final f = await pickText();
          if (f == null) return;
          final n = await s.receive(f.text);
          if (context.mounted) say(context, '$n new changes added.');
        }, icon: Icons.merge),
        if (s.isAdmin)
          OutlinedButton.icon(
              onPressed: () => saveText(context, 'decisions.csv', decisionsCsv(p)),
              icon: const Icon(Icons.table_view), label: const Text('Export all decisions (CSV)')),
      ]),
    ]);
  }
}

/// Each author's work, for the admin.
class ProgressPage extends StatefulWidget {
  final Store s;
  const ProgressPage(this.s, {super.key});
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  String stage = ta;
  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = s.project;
    if (!s.isAdmin) {
      return const PageBody('Performance', 'Each author\'s progress.', [Card(child: ListTile(leading: Icon(Icons.lock_outline), title: Text('Only an admin can see this page.')))]);
    }
    final all = [for (final a in p.authors.values) performance(p, stage, a)].where((x) => x.assigned > 0 || x.done > 0).toList();
    String pct(int a, int b) => b == 0 ? '–' : '${(100 * a / b).round()}%';
    final rows = [
      for (final x in all)
        [
          x.author.name, x.author.team, '${x.assigned}', '${x.done}', '${x.left}',
          '${x.include}', '${x.exclude}', '${x.maybe}', '${x.conflicts}', '${x.changed}',
          pct(x.agreed, x.compared),
          x.secondsPerArticle == null ? '–' : '${x.secondsPerArticle!.round()} s',
          x.lastActive == null ? '–' : when(DateTime.fromMillisecondsSinceEpoch(x.lastActive!)),
        ]
    ];
    const heads = ['Author', 'Team', 'Assigned', 'Done', 'Left', 'Include', 'Exclude', 'Maybe', 'In conflict', 'Overturned', 'Agrees with others', 'Median time', 'Last vote'];
    final teams = {for (final x in all) if (x.author.team.isNotEmpty) x.author.team}.toList()..sort();
    return PageBody('Performance', 'Progress and voting pattern of each author. Only admins see this page.', [
      Align(alignment: Alignment.centerLeft, child: StagePicker(stage, (v) => setState(() => stage = v))),
      const SizedBox(height: 16),
      if (all.isEmpty) const Text('Nobody has been assigned articles at this stage.'),
      for (final x in all)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
            Text('${x.author.name}: ${x.done} of ${x.assigned}'),
            LinearProgressIndicator(value: x.assigned == 0 ? 0 : x.done / x.assigned),
          ]),
        ),
      if (all.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(columns: [for (final h in heads) DataColumn(label: Text(h))], rows: [
            for (final r in rows) DataRow(cells: [for (final c in r) DataCell(Text(c))]),
          ]),
        ),
      for (final t in teams)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.groups_outlined),
          title: Text(t),
          subtitle: Text(() {
            final m = all.where((x) => x.author.team == t);
            return '${m.fold(0, (a, x) => a + x.done)} of ${m.fold(0, (a, x) => a + x.assigned)} votes done by ${m.length} member${m.length == 1 ? '' : 's'}';
          }()),
        ),
      if (all.isNotEmpty) ...[
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: () => saveText(context, 'performance_$stage.csv', toCsv([heads, ...rows])), icon: const Icon(Icons.download), label: const Text('Save as CSV'))),
        const SizedBox(height: 12),
        const Text('Overturned: settled conflicts where the final answer differed from this author\'s vote. '
            'Median time: gap between votes, leaving out breaks over 10 minutes. A high conflict rate can mean unclear criteria, so discuss it before judging anyone.'),
      ],
    ]);
  }
}
