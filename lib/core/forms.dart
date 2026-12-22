/// Data extraction fields, outcomes and risk of bias tools.
class FormItem {
  final String id, label;
  final List<String> options; // empty means free text
  const FormItem(this.id, this.label, [this.options = const []]);
  Map<String, dynamic> toJson() => {'id': id, 'label': label, 'options': options};
  factory FormItem.fromJson(Map j) =>
      FormItem(j['id'], j['label'], List<String>.from(j['options'] ?? const []));
}

const defaultForm = [
  FormItem('design', 'Study design'),
  FormItem('country', 'Country and setting'),
  FormItem('dates', 'Study dates'),
  FormItem('population', 'Participants (number, age, sex, eligibility)'),
  FormItem('exposure', 'Intervention or exposure'),
  FormItem('comparator', 'Comparator'),
  FormItem('followup', 'Follow-up'),
  FormItem('outcomes', 'Outcomes measured, and how'),
  FormItem('results', 'Key results'),
  FormItem('funding', 'Funding source'),
  FormItem('coi', 'Conflicts of interest'),
];

/// [measure]: RR OR RD (binary), MD SMD (continuous), PLO (proportion),
/// GENR ratio or GEND difference entered as estimate and 95% CI.
class Outcome {
  final String id, name, measure, model, subgroup;
  final bool hk, lowerIsBetter;
  const Outcome(this.id, this.name, this.measure,
      {this.model = 'REML', this.hk = true, this.subgroup = '', this.lowerIsBetter = true});
  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'measure': measure, 'model': model,
        'hk': hk, 'subgroup': subgroup, 'lower': lowerIsBetter,
      };
  factory Outcome.fromJson(Map j) => Outcome(j['id'], j['name'], j['measure'],
      model: j['model'] ?? 'REML', hk: j['hk'] ?? true,
      subgroup: j['subgroup'] ?? '', lowerIsBetter: j['lower'] ?? true);

  bool get ratio => const {'RR', 'OR', 'GENR'}.contains(measure);

  /// Numbers to extract, as (key, label).
  List<(String, String)> get inputs => switch (measure) {
        'RR' || 'OR' || 'RD' => const [
            ('e1', 'Events, intervention'), ('n1', 'Total, intervention'),
            ('e2', 'Events, comparator'), ('n2', 'Total, comparator'),
          ],
        'MD' || 'SMD' => const [
            ('m1', 'Mean, intervention'), ('s1', 'SD, intervention'), ('n1', 'Total, intervention'),
            ('m2', 'Mean, comparator'), ('s2', 'SD, comparator'), ('n2', 'Total, comparator'),
          ],
        'PLO' => const [('e1', 'Number with the condition'), ('n1', 'Total')],
        _ => const [('est', 'Estimate'), ('lo', '95% CI lower'), ('hi', '95% CI upper')],
      };
  String key(String input) => 'o:$id:$input';
}

const measureNames = {
  'RR': 'Risk ratio', 'OR': 'Odds ratio', 'RD': 'Risk difference',
  'MD': 'Mean difference', 'SMD': "Standardised mean difference (Hedges' g)",
  'PLO': 'Proportion (prevalence)', 'GENR': 'Ratio with 95% CI (HR, OR, RR)',
  'GEND': 'Difference with 95% CI',
};

class RobTool {
  final String name, use;
  final List<String> domains, levels;
  final String cite;
  const RobTool(this.name, this.use, this.domains, this.levels, this.cite);
}

const robTools = {
  'rob2': RobTool('RoB 2', 'Randomised trials', [
    'Randomisation process', 'Deviations from intended interventions',
    'Missing outcome data', 'Measurement of the outcome',
    'Selection of the reported result', 'Overall',
  ], ['Low', 'Some concerns', 'High'], 'rob2'),
  'robinsI': RobTool('ROBINS-I', 'Non-randomised studies of interventions', [
    'Confounding', 'Selection of participants', 'Classification of interventions',
    'Deviations from intended interventions', 'Missing data',
    'Measurement of outcomes', 'Selection of the reported result', 'Overall',
  ], ['Low', 'Moderate', 'Serious', 'Critical', 'No information'], 'robinsI'),
  'nos': RobTool('Newcastle-Ottawa', 'Cohort and case-control studies (enter stars)', [
    'Selection (0 to 4 stars)', 'Comparability (0 to 2 stars)', 'Outcome or exposure (0 to 3 stars)',
  ], ['0', '1', '2', '3', '4'], 'nos'),
  'quadas2': RobTool('QUADAS-2', 'Diagnostic accuracy studies', [
    'Patient selection: bias', 'Index test: bias', 'Reference standard: bias', 'Flow and timing: bias',
    'Patient selection: applicability', 'Index test: applicability', 'Reference standard: applicability',
  ], ['Low', 'High', 'Unclear'], 'quadas2'),
};

/// RoB 2: any High is High; otherwise any concern is Some concerns.
String? rob2Overall(List<String?> d) {
  if (d.any((x) => x == null || x.isEmpty)) return null;
  if (d.contains('High')) return 'High';
  return d.contains('Some concerns') ? 'Some concerns' : 'Low';
}

const gradeDown = {
  'rob': 'Risk of bias', 'inconsistency': 'Inconsistency',
  'indirectness': 'Indirectness', 'imprecision': 'Imprecision',
  'publication': 'Publication bias',
};
const gradeUp = {
  'large': 'Large effect', 'dose': 'Dose-response',
  'confounding': 'Confounding would reduce the effect',
};
const certaintyNames = ['Very low', 'Low', 'Moderate', 'High'];

/// GRADE certainty. Values are stored as text such as '1' for one level.
String certainty(Map<String, String> v) {
  int n(String k) => int.tryParse(v[k] ?? '') ?? 0;
  var level = v['start'] == 'low' ? 1 : 3;
  for (final k in gradeDown.keys) {
    level -= n(k);
  }
  for (final k in gradeUp.keys) {
    level += n(k);
  }
  return certaintyNames[level.clamp(0, 3)];
}

const protocolFields = [
  ('title', 'Title', 'Identify the report as a systematic review.'),
  ('rationale', 'Rationale', 'What is known and why this review is needed.'),
  ('objective', 'Objective or question', 'State the question with PICO or a similar structure.'),
  ('population', 'Participants or population', ''),
  ('intervention', 'Intervention or exposure', ''),
  ('comparator', 'Comparator or control', ''),
  ('outcomesMain', 'Main outcomes', 'Include how and when each is measured.'),
  ('outcomesOther', 'Additional outcomes', ''),
  ('designs', 'Study designs, settings, languages and dates', 'Give a reason for any limit.'),
  ('sources', 'Information sources', 'Databases, registers and other sources, with dates.'),
  ('selection', 'Study selection', 'How many reviewers, and how conflicts are settled.'),
  ('extraction', 'Data extraction', ''),
  ('rob', 'Risk of bias assessment', 'Name the tool and the level it is applied at.'),
  ('synthesis', 'Strategy for data synthesis', 'When you will pool, the model, and what you do if you cannot pool.'),
  ('subgroups', 'Subgroup and sensitivity analyses', ''),
  ('certainty', 'Certainty of evidence', 'For example GRADE.'),
  ('ai', 'Use of AI and automation tools', 'Name the tool, the step and how people checked it.'),
  ('funding', 'Funding and sponsors', ''),
  ('coi', 'Conflicts of interest', ''),
  ('dates', 'Anticipated start and completion dates', ''),
  ('registry', 'Registry name and registration number', 'Fill in after registering.'),
  ('amendments', 'Changes made after registration', 'Date, change and reason.'),
];
