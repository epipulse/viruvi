import 'dart:convert';
import 'dart:math';

final _rng = Random.secure();
String newId() =>
    List.generate(16, (_) => _rng.nextInt(16).toRadixString(16)).join();

/// Screening stages.
const ta = 'ta', ft = 'ft';
const stageName = {ta: 'Title and abstract', ft: 'Full text'};

const defaultReasons = [
  'Wrong population',
  'Wrong intervention or exposure',
  'Wrong comparator',
  'Wrong outcome',
  'Wrong study design',
  'Wrong publication type',
  'Not in an eligible language',
];

/// One bibliographic record exactly as imported from one source.
class Rec {
  String id, title, abstract_, authors, year, journal, doi, pmid, url, source;
  String batch;
  List<String> keywords;
  Rec({
    String? id,
    this.title = '',
    this.abstract_ = '',
    this.authors = '',
    this.year = '',
    this.journal = '',
    this.doi = '',
    this.pmid = '',
    this.url = '',
    this.source = '',
    this.batch = '',
    this.keywords = const [],
  }) : id = id ?? newId();

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'abstract': abstract_, 'authors': authors,
        'year': year, 'journal': journal, 'doi': doi, 'pmid': pmid,
        'url': url, 'source': source, 'batch': batch, 'keywords': keywords,
      };
  factory Rec.fromJson(Map<String, dynamic> j) => Rec(
        id: j['id'], title: j['title'] ?? '', abstract_: j['abstract'] ?? '',
        authors: j['authors'] ?? '', year: j['year'] ?? '',
        journal: j['journal'] ?? '', doi: j['doi'] ?? '', pmid: j['pmid'] ?? '',
        url: j['url'] ?? '', source: j['source'] ?? '', batch: j['batch'] ?? '',
        keywords: List<String>.from(j['keywords'] ?? const []),
      );
}

/// Every change is an immutable event. Combining two authors' copies is the
/// union of their events, so nobody's work can overwrite anyone else's.
class Ev {
  final String id, actor, type;
  final int ts;
  final Map<String, dynamic> data;
  Ev(this.type, this.actor, this.data, {String? id, int? ts})
      : id = id ?? newId(),
        ts = ts ?? DateTime.now().millisecondsSinceEpoch;
  String encode() => jsonEncode(
      {'id': id, 'ts': ts, 'actor': actor, 'type': type, 'data': data});
  static Ev decode(String line) {
    final j = jsonDecode(line) as Map<String, dynamic>;
    return Ev(j['type'], j['actor'], Map<String, dynamic>.from(j['data']),
        id: j['id'], ts: j['ts']);
  }
}

class Author {
  final String id, name, email, team;
  final Set<String> roles; // admin, reviewer, resolver
  final bool active;
  Author(this.id, this.name, this.email, this.team, this.roles,
      {this.active = true});
  bool get isAdmin => roles.contains('admin');
}

class Batch {
  final String id, source, kind, date, query, file;
  final int count;
  Batch(this.id, this.source, this.kind, this.date, this.query, this.file,
      this.count);
}

class Decision {
  final String by, value, reason, note; // value: include | exclude | maybe
  final int ts;
  Decision(this.by, this.value, this.reason, this.note, this.ts);
}

/// A suggestion from an AI model. It is never counted as a vote.
class AiNote {
  final String value, reason, model;
  final int ts;
  AiNote(this.value, this.reason, this.model, this.ts);
}

enum Status { unassigned, pending, conflict, include, exclude }

class StageState {
  final assigned = <String, Set<String>>{};
  final decisions = <String, Map<String, Decision>>{};
  final resolutions = <String, Decision>{};
  final signoffs = <String, int>{};
  Set<String> resolvers = {};
}
