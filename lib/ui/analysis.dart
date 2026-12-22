import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import '../core/exporters.dart';
import '../core/forms.dart';
import '../core/importers.dart';
import '../core/meta.dart';
import '../core/models.dart';
import '../core/plots.dart';
import '../core/project.dart';
import '../core/report.dart';
import '../store.dart';
import 'common.dart';
import 'connect.dart';

/// Saves an SVG as a PNG at three times its size, for Word and journals.
Future<void> savePng(BuildContext c, String name, String svg) async {
  final info = await vg.loadPicture(SvgStringLoader(svg), null);
  const k = 3.0;
  final rec = ui.PictureRecorder();
  ui.Canvas(rec)
    ..scale(k)
    ..drawPicture(info.picture);
  final img = await rec.endRecording().toImage((info.size.width * k).ceil(), (info.size.height * k).ceil());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  info.picture.dispose();
  img.dispose();
  final path = await FilePicker.saveFile(fileName: name, bytes: data!.buffer.asUint8List());
  if (c.mounted && path != null) say(c, 'Saved $name');
}

class AnalysisPage extends StatefulWidget {
  final Store s;
  const AnalysisPage(this.s, {super.key});
  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  Store get s => widget.s;
  Project get p => s.project;
  String? chosen;

  Future<void> edit([Outcome? o]) async {
    final name = TextEditingController(text: o?.name);
    var measure = o?.measure ?? 'RR', model = o?.model ?? 'REML', hk = o?.hk ?? true, sub = o?.subgroup ?? '', lower = o?.lowerIsBetter ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        final binary = const {'RR', 'OR', 'RD'}.contains(measure);
        if (model == 'MH' && !binary) model = 'FE';
        return AlertDialog(
          title: Text(o == null ? 'New outcome' : 'Edit outcome'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [
                const SizedBox(height: 2),
                TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Outcome, for example Death at 30 days')),
                DropdownMenu<String>(width: 440, label: const Text('Effect measure'), initialSelection: measure, dropdownMenuEntries: [for (final e in measureNames.entries) DropdownMenuEntry(value: e.key, label: e.value)], onSelected: (v) => set(() => measure = v!)),
                DropdownMenu<String>(
                    key: ValueKey(binary), width: 440, label: const Text('Model'), initialSelection: model,
                    dropdownMenuEntries: [
                      const DropdownMenuEntry(value: 'REML', label: 'Random effects, REML'),
                      const DropdownMenuEntry(value: 'DL', label: 'Random effects, DerSimonian-Laird'),
                      const DropdownMenuEntry(value: 'FE', label: 'Fixed effect, inverse variance'),
                      if (binary) const DropdownMenuEntry(value: 'MH', label: 'Fixed effect, Mantel-Haenszel'),
                    ],
                    onSelected: (v) => set(() => model = v!)),
                if (model == 'REML' || model == 'DL')
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Hartung-Knapp interval'), subtitle: const Text('Safer when there are few studies.'), value: hk, onChanged: (v) => set(() => hk = v)),
                DropdownMenu<String>(
                    width: 440, label: const Text('Subgroups'), initialSelection: sub,
                    dropdownMenuEntries: [
                      const DropdownMenuEntry(value: '', label: 'None'),
                      const DropdownMenuEntry(value: 'group', label: 'Group typed with the study data'),
                      for (final f in p.form) DropdownMenuEntry(value: f.id, label: f.label),
                    ],
                    onSelected: (v) => set(() => sub = v!)),
                if (measure != 'PLO')
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Lower values favour the intervention'), value: lower, onChanged: (v) => set(() => lower = v)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, name.text.trim().isNotEmpty), child: const Text('Save')),
          ],
        );
      }),
    );
    if (ok != true) return;
    final id = o?.id ?? newId();
    s.send('outcome', Outcome(id, name.text.trim(), measure, model: model, hk: hk, subgroup: sub, lowerIsBetter: lower).toJson());
    setState(() => chosen = id);
  }

  Future<void> study(Outcome o, [String? id]) async {
    final v = p.manualVals[id] ?? const <String, String>{};
    final name = TextEditingController(text: p.manual[id]?.title), year = TextEditingController(text: p.manual[id]?.year), group = TextEditingController(text: v['f:group']);
    final nums = {for (final (k, _) in o.inputs) k: TextEditingController(text: v[o.key(k)])};
    String? why;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(id == null ? 'Add a study' : 'Edit study'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                const SizedBox(height: 2),
                TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Study, for example Kumar et al.')),
                TextField(controller: year, decoration: const InputDecoration(labelText: 'Year')),
                TextField(controller: group, decoration: const InputDecoration(labelText: 'Subgroup (optional)')),
                for (final (k, l) in o.inputs) TextField(controller: nums[k], keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: InputDecoration(labelText: l)),
                if (why != null) Text(why!, style: TextStyle(color: Theme.of(d).colorScheme.error)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(
                onPressed: () {
                  final raw = {for (final e in nums.entries) e.key: double.tryParse(e.value.text.replaceAll(',', '').trim())};
                  String? bad;
                  if (name.text.trim().isEmpty) {
                    bad = 'Enter a study name.';
                  } else if (raw.values.any((x) => x == null)) {
                    bad = 'Enter a number in every box.';
                  } else if (effectOf(o.measure, raw.cast(), (r) => bad = 'Check the numbers: $r.') != null) {
                    return Navigator.pop(d, true);
                  }
                  set(() => why = bad);
                },
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    s.send('manual', {'id': id ?? newId(), 'title': name.text.trim(), 'year': year.text.trim(), 'vals': {'f:group': group.text, for (final e in nums.entries) o.key(e.key): e.value.text.replaceAll(',', '').trim()}});
  }

  List<String> heads(Outcome o) => ['study', 'year', 'group', for (final (k, _) in o.inputs) k];

  Future<void> importCsv(Outcome o) async {
    final f = await pickText();
    if (f == null) return;
    final rows = parseCsv(f.text.replaceFirst('\uFEFF', '')), want = heads(o);
    if (rows.length < 2) throw const FormatException('The file has no studies.');
    final h = [for (final c in rows.first) c.trim().toLowerCase()];
    final missing = [for (final k in want) if (k != 'year' && k != 'group' && !h.contains(k)) k];
    if (missing.isNotEmpty) throw FormatException('Missing columns: ${missing.join(', ')}. Save the CSV template to see the layout.');
    String at(List<String> r, String k) {
      final i = h.indexOf(k);
      return i < 0 || i >= r.length ? '' : r[i].trim();
    }

    // The same study in a second file adds its numbers for the new outcome.
    final known = {for (final m in p.manual.values) '${m.title.toLowerCase()}|${m.year}': m.id};
    var n = 0;
    for (final r in rows.skip(1)) {
      if (at(r, 'study').isEmpty) continue;
      final id = known.putIfAbsent('${at(r, 'study').toLowerCase()}|${at(r, 'year')}', newId);
      s.send('manual', {
        'id': id, 'title': at(r, 'study'), 'year': at(r, 'year'),
        'vals': {if (at(r, 'group').isNotEmpty) 'f:group': at(r, 'group'), for (final (k, _) in o.inputs) o.key(k): at(r, k).replaceAll(',', '')},
      });
      n++;
    }
    if (mounted) say(context, '$n studies imported.');
  }

  @override
  Widget build(BuildContext context) {
    final list = p.outcomes.values.toList();
    final o = p.outcomes[chosen] ?? list.firstOrNull;
    return PageBody('Analysis', 'Pool results across studies. Data come from extraction, or can be typed or imported here to run a meta-analysis on its own.', [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final x in list) ChoiceChip(label: Text(x.name), selected: x.id == o?.id, onSelected: (_) => setState(() => chosen = x.id)),
        if (s.isAdmin) ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Add outcome'), onPressed: edit),
      ]),
      const SizedBox(height: 16),
      if (o == null) const Text('Add an outcome to begin.') else ...result(o),
    ], cite: const ['dl1986', 'mh1959', 'hksj', 'i2', 'metafor']);
  }

  List<Widget> result(Outcome o) {
    final a = analyse(p, o), r = a.pooled, t = Theme.of(context).textTheme, eg = a.effects.length >= 10 ? egger(a.effects) : null;
    final file = o.name.replaceAll(RegExp(r'[^\w]+'), '_');
    return [
      Text('${measureNames[o.measure]}. ${modelText(o)}'),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        if (s.isAdmin) ...[
          FilledButton.icon(onPressed: () => study(o), icon: const Icon(Icons.add), label: const Text('Add study data')),
          Busy('Import CSV', () => importCsv(o), icon: Icons.upload_file),
          OutlinedButton(onPressed: () => edit(o), child: const Text('Edit outcome')),
          OutlinedButton(
              onPressed: () async {
                if (await confirm(context, 'Remove "${o.name}"?', 'The extracted numbers are kept, but this outcome leaves the analysis and report.', 'Remove')) s.send('outcome', {'id': o.id, 'off': true});
              },
              child: const Text('Remove')),
        ],
        OutlinedButton(onPressed: () => saveText(context, 'template_$file.csv', toCsv([heads(o)])), child: const Text('CSV template')),
        if (r != null) OutlinedButton(onPressed: () => saveText(context, '$file.R', metaforScript(a)), child: const Text('R script to check this')),
      ]),
      const SizedBox(height: 16),
      if (r != null) ...[
        Text(ci(o, r.y, r.lo, r.hi), style: t.headlineMedium),
        Text('Pooled ${measureNames[o.measure]!.split(' (').first.toLowerCase()} with 95% confidence interval, ${r.k} ${r.k == 1 ? 'study' : 'studies'}'
            '${o.measure == 'PLO' ? '' : ', p ${r.p < .001 ? '' : '= '}${fmtP(r.p)}'}'),
        Text('I² ${fmt(r.i2, 1)}%, tau² ${fmt(r.tau2, 4)}, Q ${fmt(r.q)} (p ${r.pQ < .001 ? '' : '= '}${fmtP(r.pQ)})'
            '${r.piLo == null ? '' : '. 95% prediction interval ${fmt(shown(o, r.piLo!))} to ${fmt(shown(o, r.piHi!))}'}'),
        if (r.k == 1) const Text('Only one study, so this is that study\'s result and not a pooled result.'),
        if (r.k == 2 && o.hk && o.model != 'FE' && o.model != 'MH') const Text('With two studies the Hartung-Knapp interval can be extremely wide.'),
        const SizedBox(height: 16),
        PlotPanel(s, a, file, key: ValueKey(o.id)),
        const SizedBox(height: 12),
        if (a.effects.length < 10)
          const Text('A funnel plot and Egger\'s test are not reliable with fewer than 10 studies.')
        else if (eg != null)
          Row(children: [
            Flexible(child: Text('Egger\'s test: intercept ${fmt(eg.intercept)}, p ${eg.p < .001 ? '' : '= '}${fmtP(eg.p)}. A small p suggests small-study effects, which can have causes other than publication bias.')),
            const Cite(['egger1997']),
          ]),
        if (a.leaveOneOut.isNotEmpty)
          ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Leave one study out'), children: [
            for (final (l, x) in a.leaveOneOut) ListTile(dense: true, title: Text('Without $l'), trailing: Text('${ci(o, x.y, x.lo, x.hi)}   I² ${fmt(x.i2, 0)}%')),
          ]),
      ] else
        const Text('No usable data yet.'),
      if (a.skipped.isNotEmpty)
        ExpansionTile(tilePadding: EdgeInsets.zero, initiallyExpanded: r == null, title: Text('${a.skipped.length} studies are not in this analysis'), children: [
          for (final (l, why) in a.skipped) ListTile(dense: true, title: Text(l), subtitle: Text(why)),
        ]),
      if (p.manual.isNotEmpty)
        ExpansionTile(tilePadding: EdgeInsets.zero, title: Text('Studies entered here (${p.manual.length})'), children: [
          for (final m in p.manual.values)
            ListTile(
              dense: true, title: Text('${m.title} ${m.year}'),
              subtitle: Text([for (final (k, _) in o.inputs) '$k ${p.manualVals[m.id]?[o.key(k)] ?? '–'}'].join('   ')),
              trailing: !s.isAdmin
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => study(o, m.id)),
                      IconButton(
                          tooltip: 'Remove', icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await confirm(context, 'Remove ${m.title}?', 'It is removed from every outcome.', 'Remove')) s.send('manual', {'id': m.id, 'off': true});
                          }),
                    ]),
            ),
        ]),
    ];
  }
}

/// A forest or funnel plot with its display options.
class PlotPanel extends StatefulWidget {
  final Store s;
  final Analysis a;
  final String file;
  const PlotPanel(this.s, this.a, this.file, {super.key});
  @override
  State<PlotPanel> createState() => _PlotPanelState();
}

class _PlotPanelState extends State<PlotPanel> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true; // unsaved options survive scrolling
  late Map<String, String> v = {...?widget.s.project.docs['plot:${widget.a.o.id}']};
  bool funnel = false, options = false;
  int version = 0;

  Widget words(String k, String label, {String? help, double width = 230}) => SizedBox(
        width: width,
        child: TextFormField(
            key: ValueKey('$k$version'), initialValue: v[k],
            decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2),
            onChanged: (x) => setState(() => v[k] = x)),
      );
  Widget flag(String k, String label, [bool or = true]) => FilterChip(
      label: Text(label), selected: PlotStyle(v).on(k, or), onSelected: (x) => setState(() => v[k] = x ? 'yes' : 'no'));
  Widget pick(String k, String label, Map<String, String> items, String or) => DropdownMenu<String>(
      key: ValueKey('$k$version'), width: 230, label: Text(label), initialSelection: v[k] ?? or,
      dropdownMenuEntries: [for (final e in items.entries) DropdownMenuEntry(value: e.value, label: e.key)],
      onSelected: (x) => setState(() => v[k] = x!));

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.s, a = widget.a, o = a.o, st = PlotStyle(v);
    final svg = funnel ? funnelSvg(a, st) : forestSvg(a, st), name = '${widget.file}_${funnel ? 'funnel' : 'forest'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Forest plot')), ButtonSegment(value: true, label: Text('Funnel plot'))],
            selected: {funnel}, onSelectionChanged: (x) => setState(() => funnel = x.first)),
        OutlinedButton.icon(onPressed: () => setState(() => options = !options), icon: const Icon(Icons.tune), label: Text(options ? 'Hide options' : 'Customise')),
        Busy('Save PNG', () => savePng(context, '$name.png', svg), icon: Icons.image_outlined),
        OutlinedButton.icon(onPressed: () => saveText(context, '$name.svg', svg), icon: const Icon(Icons.download), label: const Text('Save SVG')),
      ]),
      if (options)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
              Wrap(spacing: 12, runSpacing: 14, children: [
                if (!funnel) ...[
                  words('title', 'Title'),
                  words('studyHeading', 'Study column heading'),
                  if (o.measure != 'GENR' && o.measure != 'GEND') ...[words('groupA', 'First group name'), if (o.measure != 'PLO') words('groupB', 'Second group name')],
                  words('effectHeading', 'Effect column heading'),
                  words('overallLabel', 'Overall row label'),
                  if (o.measure != 'PLO') ...[words('leftText', 'Text left of the line'), words('rightText', 'Text right of the line')],
                  words('min', 'Axis from', help: o.ratio ? 'For example 0.1' : null), words('max', 'Axis to', help: o.ratio ? 'For example 10' : null),
                  pick('order', 'Study order', const {'As entered': 'entered', 'Name': 'name', 'Year': 'year', 'Effect size': 'effect', 'Weight': 'weight'}, 'entered'),
                  pick('decimals', 'Decimal places', const {'1': '1', '2': '2', '3': '3', '4': '4'}, '${st.decimals(o)}'),
                  pick('pooledColour', 'Pooled result colour', plotColours, '#B3261E'),
                ] else ...[
                  words('funnelTitle', 'Title'), words('funnelX', 'Horizontal axis label'),
                  words('funnelMin', 'Axis from'), words('funnelMax', 'Axis to'),
                ],
                pick('colour', 'Study colour', plotColours, '#0E6B61'),
                pick('size', 'Text size', const {'Small': '11', 'Normal': '13', 'Large': '16', 'Very large': '20'}, '13'),
                pick('marker', 'Marker size', const {'Small': '60', 'Normal': '100', 'Large': '150', 'Very large': '200'}, '100'),
              ]),
              Wrap(spacing: 8, runSpacing: 8, children: funnel
                  ? [flag('limits', '95% limits'), flag('centre', 'Centre line'), flag('names', 'Study names', false), if (o.measure != 'PLO') flag('contours', 'Significance shading', false)]
                  : [
                      if (o.measure != 'GENR' && o.measure != 'GEND') flag('counts', 'Raw numbers', false),
                      flag('weights', 'Weights'), flag('overall', 'Overall result'), flag('pooledLine', 'Line at pooled effect'),
                      flag('interval', 'Prediction interval'), if (o.measure != 'PLO') flag('favours', 'Favours text'), flag('stats', 'Heterogeneity text'),
                    ]),
              Wrap(spacing: 12, runSpacing: 12, children: [
                if (s.isAdmin)
                  FilledButton(
                      onPressed: () {
                        s.send('doc', {'doc': 'plot:${o.id}', 'vals': v});
                        say(context, 'Plot style saved. The report uses it too.');
                      },
                      child: const Text('Save style')),
                TextButton(
                    onPressed: () => setState(() {
                          v = {for (final k in v.keys) k: ''};
                          version++;
                        }),
                    child: const Text('Use defaults')),
              ]),
            ]),
          ),
        ),
      Tooltip(
        message: 'Enlarge',
        child: InkWell(
          onTap: () => showDialog<void>(
              context: context,
              builder: (d) => Dialog.fullscreen(
                    child: Stack(children: [
                      Positioned.fill(child: InteractiveViewer(maxScale: 8, child: ColoredBox(color: Colors.white, child: SvgPicture.string(svg)))),
                      Positioned(top: 8, right: 8, child: SafeArea(child: IconButton.filled(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(d)))),
                    ]),
                  )),
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topLeft, child: SvgPicture.string(svg, semanticsLabel: funnel ? 'Funnel plot' : 'Forest plot')),
        ),
      ),
    ]);
  }
}

class GradePage extends StatelessWidget {
  final Store s;
  const GradePage(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project, t = Theme.of(context).textTheme.titleMedium;
    final tools = {for (final i in p.includedStudies) p.agreed(i, 'robtool')}.whereType<String>().where(robTools.containsKey);
    return PageBody('Certainty', 'Risk of bias summary, then a GRADE rating for each outcome.', [
      Text('Risk of bias', style: t),
      if (tools.isEmpty) const Text('No agreed assessments yet. They come from Extract and assess.'),
      for (final x in tools) ...[
        const SizedBox(height: 8),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topLeft, child: SvgPicture.string(robSvg(p, x), semanticsLabel: 'Risk of bias table')),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => saveText(context, 'risk_of_bias_$x.svg', robSvg(p, x)), child: const Text('Save SVG'))),
      ],
      const SizedBox(height: 24),
      Text('GRADE', style: t),
      if (p.outcomes.isEmpty) const Text('Add outcomes on the Analysis page first.'),
      for (final (i, o) in p.outcomes.values.indexed)
        () {
          final g = p.docs['grade:${o.id}'] ?? const <String, String>{}, row = summaryRows(p)[i];
          void set(String k, String v) => s.send('doc', {'doc': 'grade:${o.id}', 'vals': {k: v}});
          Widget rate(String k, String label, bool up) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(width: 190, child: Text(label)),
                  SegmentedButton<String>(
                      segments: [for (final n in up && k != 'large' ? const ['0', '1'] : const ['0', '1', '2']) ButtonSegment(value: n, label: Text(n == '0' ? 'No change' : '${up ? '+' : '−'}$n'))],
                      selected: {g[k] ?? '0'}, onSelectionChanged: s.isAdmin ? (v) => set(k, v.first) : null),
                  TextButton(
                      onPressed: !s.isAdmin
                          ? null
                          : () async {
                              final x = await askText(context, '$label: reason', initial: g['why:$k'] ?? '', label: 'Reason');
                              if (x != null) set('why:$k', x);
                            },
                      child: Text((g['why:$k'] ?? '').isEmpty ? 'Add reason' : g['why:$k']!)),
                ]),
              );
          return Card(
            child: ExpansionTile(
              title: Text(o.name), subtitle: Text('${row[2]}\nCertainty: ${row[3]}'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start, childrenPadding: const EdgeInsets.all(16),
              children: [
                const Text('Start from'),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                    emptySelectionAllowed: true,
                    segments: const [ButtonSegment(value: 'high', label: Text('High: trials')), ButtonSegment(value: 'low', label: Text('Low: observational'))],
                    selected: {?g['start']}, onSelectionChanged: s.isAdmin ? (v) => set('start', v.firstOrNull ?? '') : null),
                const SizedBox(height: 12),
                const Text('Lower the rating for'),
                for (final e in gradeDown.entries) rate(e.key, e.value, false),
                if (g['start'] == 'low') ...[
                  const SizedBox(height: 8),
                  const Text('Raise the rating for'),
                  for (final e in gradeUp.entries) rate(e.key, e.value, true),
                ],
              ],
            ),
          );
        }(),
      if (p.outcomes.isNotEmpty) ...[
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: () => saveText(context, 'summary_of_findings.csv', gradeCsv(p)), icon: const Icon(Icons.table_view), label: const Text('Summary of findings (CSV)'))),
      ],
    ], cite: const ['grade', 'rob2', 'robinsI']);
  }
}

class ReportPage extends StatelessWidget {
  final Store s;
  const ReportPage(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = s.project, c = p.docs['prisma'] ?? const <String, String>{};
    return PageBody('Report', 'Everything recorded in this review, put together for your manuscript.', [
      Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: () => saveText(context, 'review_report.html', reportHtml(p)), icon: const Icon(Icons.description_outlined), label: const Text('Save full report'))),
      const SizedBox(height: 8),
      const Text('The report is a web page. Open it in a browser, or in Word to edit it. It has methods, searches, the PRISMA diagram, study tables, plots, GRADE and the checklist.'),
      const SizedBox(height: 24),
      Text('Methods text from your records', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      SelectableText(methodsText(p).join('\n')),
      const SizedBox(height: 24),
      Text('PRISMA 2020 checklist: ${c.length} of ${prismaItems.length} done', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      for (final (n, topic, what) in prismaItems)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(c[n] == null ? Icons.radio_button_unchecked : Icons.check_circle_outline),
          title: Text('$n. $topic'), subtitle: Text(c[n] == null ? what : '$what\nReported in: ${c[n]}'),
          trailing: !s.isAdmin
              ? null
              : TextButton(
                  onPressed: () async {
                    final x = await askText(context, '$n. $topic', initial: c[n] ?? '', label: 'Page or section');
                    if (x != null) s.send('doc', {'doc': 'prisma', 'vals': {n: x}});
                  },
                  child: Text(c[n] == null ? 'Add place' : 'Change')),
        ),
    ], cite: const ['prisma2020', 'prisma2020ee', 'swim']);
  }
}
