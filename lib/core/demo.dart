/// Made-up articles for the sample review and the browser demo.
String demoRis(int part) {
  const drugs = ['Zentrol', 'Calmetin', 'Nivoral', 'Ardexin'];
  const pops = ['adults with type 2 diabetes', 'pregnant women', 'older adults in rural clinics', 'school children', 'patients with hypertension'];
  const designs = ['a randomised controlled trial', 'a retrospective cohort study', 'a narrative review', 'a cross-sectional survey', 'a pilot randomised trial'];
  final b = StringBuffer();
  for (var i = 0; i < 40; i++) {
    final n = part == 0 ? i : i + 28; // the two files overlap by 12 articles
    final d = drugs[n % 4], p = pops[(n ~/ 4) % 5], s = designs[(n * 3 + n ~/ 5) % 5];
    final extra = part == 1 && n < 34 ? '.' : '';
    b.writeln('TY  - JOUR');
    b.writeln('TI  - Effect of $d on blood pressure in $p: $s (sample ${n + 1})$extra');
    b.writeln('AU  - Sample, Author${n + 1}');
    b.writeln('AU  - Example, Second');
    b.writeln('PY  - ${2005 + n % 20}');
    b.writeln('JO  - Journal of Made-up Results');
    b.writeln('DO  - 10.9999/sample.${n < 36 || part == 0 ? n + 1 : 'b${n + 1}'}');
    b.writeln('AB  - BACKGROUND: This is an invented abstract for practice. METHODS: We studied $p using $s. Participants received $d or usual care for ${8 + n % 12} weeks. RESULTS: Mean systolic blood pressure changed by ${n % 9 + 1} mmHg. CONCLUSION: This text is not real evidence.');
    b.writeln('KW  - blood pressure');
    b.writeln('ER  - ');
    b.writeln();
  }
  return b.toString();
}
