import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/demo.dart';
import '../core/importers.dart';
import '../core/forms.dart';
import '../core/models.dart';
import '../io/disk.dart';
import '../store.dart';
import 'admin.dart';
import 'analysis.dart';
import 'common.dart';
import 'connect.dart';
import 'extract.dart';
import 'info.dart';
import 'plan.dart';
import 'screening.dart';

class Home extends StatelessWidget {
  final Store s;
  const Home(this.s, {super.key});

  Future<void> _new(BuildContext context) async {
    final n = TextEditingController(), q = TextEditingController();
    final a = TextEditingController(), e = TextEditingController(text: s.cloud.email);
    var start = 'full';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('New review'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
              const SizedBox(height: 4),
              DropdownMenu<String>(
                  width: 440, label: const Text('Where do you want to start?'), initialSelection: start,
                  dropdownMenuEntries: const [
                    DropdownMenuEntry(value: 'full', label: 'From the beginning'),
                    DropdownMenuEntry(value: 'ft', label: 'Full-text screening'),
                    DropdownMenuEntry(value: 'inc', label: 'Data extraction and risk of bias'),
                    DropdownMenuEntry(value: 'meta', label: 'Meta-analysis only'),
                  ],
                  onSelected: (v) => start = v!),
              TextField(controller: n, autofocus: true, decoration: const InputDecoration(labelText: 'Review title')),
              TextField(controller: q, maxLines: 2, decoration: const InputDecoration(labelText: 'Review question')),
              TextField(controller: a, decoration: const InputDecoration(labelText: 'Your name (you will be the admin)')),
              TextField(controller: e, decoration: const InputDecoration(labelText: 'Your Gmail address (optional)')),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () {
                if (n.text.trim().isEmpty || a.text.trim().isEmpty) {
                  say(context, 'Enter a review title and your name.');
                } else {
                  Navigator.pop(d, true);
                }
              },
              child: const Text('Create review')),
        ],
      ),
    );
    if (ok == true) {
      await s.create(n.text.trim(), q.text.trim(), a.text.trim(), e.text.trim(), startAt: start);
    }
  }

  Future<void> _sample() async {
    await s.create('Sample review (made-up data)',
        'Do the sample drugs lower blood pressure?', 'You (admin)', '');
    final me = s.me;
    s.send('project', {
      'criteria': 'Include: randomised trials of a sample drug.\nExclude: reviews, surveys and cohort studies.',
      'hiInc': ['randomised', 'trial'],
      'hiExc': ['narrative review', 'survey', 'retrospective'],
    });
    for (final (i, src) in ['PubMed', 'Scopus'].indexed) {
      final b = newId();
      s.send('import', {
        'id': b, 'source': src, 'kind': 'database', 'date': '2026-12-01',
        'query': 'sample drug AND blood pressure', 'file': 'sample.ris',
        'records': [
          for (final r in parseRefs(demoRis(i)).records)
            (r..source = src..batch = b).toJson()
        ],
      });
    }
    final other = newId();
    s.send('author', {'id': other, 'name': 'Sample colleague', 'roles': ['reviewer']});
    final ids = s.project.unique.keys.take(12).toList();
    s.send('assign', {'stage': ta, 'map': {for (final r in ids) r: [me, other]}});
    for (final r in ids) {
      final trial = s.project.unique[r]!.title.contains('trial');
      s.send('decide', {'stage': ta, 'rid': r, 'value': trial ? 'include' : 'exclude'}, actor: other);
    }
    // Typed-in studies, so the plots have something to show.
    final o = Outcome(newId(), 'Sample outcome: stroke', 'RR');
    s.send('outcome', o.toJson());
    const n = [(4, 100, 9, 100), (12, 150, 20, 148), (3, 60, 7, 61), (30, 400, 41, 395), (8, 90, 8, 92), (15, 210, 29, 205), (2, 45, 6, 44), (22, 300, 25, 310), (5, 80, 11, 82), (40, 600, 58, 610), (1, 30, 4, 31)];
    for (final (i, x) in n.indexed) {
      s.send('manual', {
        'id': newId(), 'title': 'Made-up study ${i + 1}', 'year': '${2010 + i}',
        'vals': {o.key('e1'): '${x.$1}', o.key('n1'): '${x.$2}', o.key('e2'): '${x.$3}', o.key('n2'): '${x.$4}'},
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: PageBody(appName, appTagline, [
            Align(alignment: Alignment.centerLeft, child: SvgPicture.asset('assets/logo.svg', width: 72, semanticsLabel: 'Viruvi logo')),
            const SizedBox(height: 16),
            if (isDemo)
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('This is a demo. Nothing is saved after you close the page.'))),
            Wrap(spacing: 12, runSpacing: 12, children: [
              FilledButton.icon(onPressed: () => _new(context), icon: const Icon(Icons.add), label: const Text('New review')),
              OutlinedButton.icon(
                  onPressed: () async {
                    final f = await pickText();
                    if (f == null) return;
                    try {
                      await s.receive(f.text);
                    } catch (e) {
                      if (context.mounted) say(context, e is FormatException ? e.message : '$e');
                    }
                  },
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('Open a shared file')),
              if (!isDemo) ...[
                if (s.cloud.auth.available) Busy('Join from Google Drive', s.cloud.joinFromDrive, icon: Icons.add_to_drive),
                Busy('Connect to a PC over Wi-Fi', () => joinWifiDialog(context, s), icon: Icons.wifi_find),
              ],
              OutlinedButton.icon(onPressed: _sample, icon: const Icon(Icons.science_outlined), label: const Text('Try the sample review')),
            ]),
            const SizedBox(height: 24),
            Text('Your reviews', style: Theme.of(context).textTheme.titleMedium),
            if (s.reviews.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No reviews yet. Create one, or try the sample.')),
            for (final r in s.reviews)
              Card(
                child: ListTile(
                  title: Text(r.name),
                  subtitle: Text('${r.records} records'),
                  onTap: () => s.open(r.id),
                  trailing: IconButton(
                    tooltip: 'Remove from this device',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(context, 'Remove "${r.name}"?',
                          'It will be removed from this list. Copies held by other authors are not affected.', 'Remove')) {
                        await s.disk.delete(r.id);
                        await s.refresh();
                      }
                    },
                  ),
                ),
              ),
            const SizedBox(height: 24),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                  onPressed: () => launchUrl(Uri.parse(publisherUrl), mode: LaunchMode.externalApplication),
                  child: const Text('Published by $publisher')),
            ),
          ]),
        ),
      );
}

class Shell extends StatefulWidget {
  final Store s;
  const Shell(this.s, {super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late String page = s.project.startAt == 'meta' ? 'Analysis' : 'Overview';
  Store get s => widget.s;

  late final Map<String, (IconData, Widget Function())> pages = {
    'Overview': (Icons.home_outlined, () => Overview(s, (p) => setState(() => page = p))),
    'Setup': (Icons.tune, () => SetupPage(s)),
    'Protocol': (Icons.edit_note, () => ProtocolPage(s)),
    'Search': (Icons.search, () => SearchPage(s)),
    'Authors': (Icons.people_outline, () => AuthorsPage(s)),
    'Share': (Icons.sync, () => SharePage(s)),
    'Import': (Icons.upload_file, () => ImportPage(s)),
    'Duplicates': (Icons.content_copy, () => DuplicatesPage(s)),
    'Assign': (Icons.assignment_ind_outlined, () => AssignPage(s)),
    'Screen': (Icons.fact_check_outlined, () => ScreenPage(s)),
    'Conflicts': (Icons.balance, () => ConflictsPage(s)),
    'AI': (Icons.auto_awesome, () => AiPage(s)),
    'Performance': (Icons.query_stats, () => ProgressPage(s)),
    'Agreement': (Icons.handshake_outlined, () => AgreementPage(s)),
    'PRISMA': (Icons.account_tree_outlined, () => PrismaPage(s)),
    'Extract': (Icons.table_rows_outlined, () => ExtractPage(s)),
    'Analysis': (Icons.analytics_outlined, () => AnalysisPage(s)),
    'Certainty': (Icons.verified_outlined, () => GradePage(s)),
    'Report': (Icons.description_outlined, () => ReportPage(s)),
    'Guide': (Icons.help_outline, () => const GuidePage()),
    'References': (Icons.menu_book_outlined, () => const ReferencesPage()),
  };

  /// Headings in the menu, by the first page under each.
  static const groups = {'Setup': 'Plan', 'Share': 'Team and articles', 'Screen': 'Screen', 'Extract': 'Analyse and report', 'Guide': 'Help'};

  @override
  Widget build(BuildContext context) {
    if (s.author == null) return WhoPage(s);
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final names = [for (final n in pages.keys) if (n != 'Performance' || s.isAdmin) n];
    if (!names.contains(page)) page = 'Overview';
    Widget nav() => ListView(key: const Key('nav'), padding: const EdgeInsets.all(8), children: [
          for (final n in names) ...[
            if (groups[n] case final g?)
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(g, style: Theme.of(context).textTheme.labelLarge)),
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              leading: Icon(pages[n]!.$1),
              title: Text(n),
              selected: n == page,
              selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
              onTap: () {
                setState(() => page = n);
                if (!wide) Navigator.pop(context);
              },
            ),
          ],
        ]);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.project.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (s.cloud.lastSync != null || s.cloud.status.isNotEmpty)
            IconButton(
                tooltip: s.cloud.status.isEmpty ? 'Synced ${when(s.cloud.lastSync!)}' : s.cloud.status,
                icon: Icon(s.cloud.status.isEmpty ? Icons.cloud_done_outlined : Icons.sync_problem),
                onPressed: () => setState(() => page = 'Share')),
          TextButton.icon(
              onPressed: () => s.setMe(''),
              icon: const Icon(Icons.person_outline),
              label: Text(s.author!.name)),
          IconButton(tooltip: 'Close review', icon: const Icon(Icons.close), onPressed: s.close),
        ],
      ),
      drawer: wide ? null : Drawer(child: SafeArea(child: Material(child: nav()))),
      body: SafeArea(
        child: Column(children: [
          if (s.error != null)
            MaterialBanner(content: Text(s.error!), actions: [
              TextButton(onPressed: () => setState(() => s.error = null), child: const Text('Dismiss'))
            ]),
          Expanded(
            child: Row(children: [
              if (wide) ...[
                SizedBox(width: 200, child: Material(child: nav())),
                const VerticalDivider(width: 1),
              ],
              Expanded(child: KeyedSubtree(key: ValueKey(page), child: pages[page]!.$2())),
            ]),
          ),
        ]),
      ),
    );
  }
}

class WhoPage extends StatelessWidget {
  final Store s;
  const WhoPage(this.s, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(s.project.name), actions: [
          IconButton(tooltip: 'Close review', icon: const Icon(Icons.close), onPressed: s.close)
        ]),
        body: PageBody('Who are you?',
            s.cloud.signedIn ? 'You are signed in as ${s.cloud.email}. If your name is locked, ask the admin to put this address in Authors.' : 'Your votes are recorded under this name.', [
          for (final a in s.project.activeAuthors)
            Card(
                child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(a.name),
                    subtitle: Text([a.roles.join(', '), a.team].where((x) => x.isNotEmpty).join('  ·  ')),
                    enabled: s.cloud.mayBe(a),
                    onTap: () => s.setMe(a.id))),
        ]),
      );
}
