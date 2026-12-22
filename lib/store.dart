import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'core/models.dart';
import 'core/project.dart';
import 'io/disk.dart';
import 'io/disk_api.dart';
import 'sync.dart';

const appName = 'Viruvi';
const appTagline = 'Systematic Review Manager';
const publisher = 'Epinava', publisherUrl = 'https://epinava.org';

/// Holds the open review and saves every change as it happens.
class Store extends ChangeNotifier {
  final DiskApi disk;
  Store([DiskApi? d]) : disk = d ?? Disk();
  late final Cloud cloud = Cloud(this);

  /// Settings for this device only.
  Map<String, dynamic> prefs = {};
  Future<void> init() async {
    prefs = await disk.settings();
    await refresh();
  }

  Future<void> savePrefs() => disk.saveSettings(prefs);
  void _remember() {
    if (me.isEmpty || openId == null) return;
    (prefs['me'] ??= <String, dynamic>{})[openId!] = me;
    savePrefs().ignore();
  }

  void changed() => notifyListeners();

  List<({String id, String name, int records})> reviews = [];
  String? openId;
  Project project = Project();
  String me = '';
  String? error;
  Future<void> _writes = Future.value();

  Author? get author => project.authors[me];
  bool get isAdmin => author?.isAdmin ?? false;

  static Iterable<Ev> decodeLines(String text) sync* {
    for (final l in const LineSplitter().convert(text)) {
      if (!l.startsWith('{')) continue;
      Ev? e;
      try {
        e = Ev.decode(l);
      } catch (_) {
        // A line cut short by a crash is skipped; all others stay usable.
      }
      if (e != null) yield e;
    }
  }

  Future<void> refresh() async {
    final list = <({String id, String name, int records})>[];
    for (final id in await disk.list()) {
      final p = Project.from(decodeLines(await disk.read(id)));
      list.add((id: id, name: p.name, records: p.records.length));
    }
    reviews = list..sort((a, b) => a.name.compareTo(b.name));
    notifyListeners();
  }

  Future<void> create(String name, String question, String authorName,
      String email, {String startAt = 'full'}) async {
    openId = newId();
    me = newId();
    project = Project();
    send('project', {'name': name, 'question': question, 'startAt': startAt});
    send('author', {
      'id': me, 'name': authorName, 'email': email,
      'roles': ['admin', 'reviewer'],
    });
    _remember();
    await _writes;
    await refresh();
  }

  Future<void> open(String id) async {
    project = Project.from(decodeLines(await disk.read(id)));
    openId = id;
    // With more than one author the user says who they are, once per device.
    final last = prefs['me']?[id];
    me = project.activeAuthors.length == 1
        ? project.activeAuthors.first.id
        : project.activeAuthors.any((a) => a.id == last) ? last : '';
    notifyListeners();
    cloud.opened();
  }

  void close() {
    cloud.closed();
    openId = null;
    me = '';
    project = Project();
    refresh();
  }

  void setMe(String id) {
    me = id;
    _remember();
    notifyListeners();
  }

  void send(String type, Map<String, dynamic> data, {String? actor}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final e = Ev(type, actor ?? me, data,
        ts: now > project.lastTs ? now : project.lastTs + 1);
    project.add(e);
    _save('${e.encode()}\n');
    notifyListeners();
    cloud.soon();
  }

  void _save(String text) {
    final id = openId!;
    _writes = _writes.then((_) => disk.append(id, text)).catchError((Object e) {
      error = 'Your last change could not be saved: $e';
      notifyListeners();
    });
  }

  Future<void> flush() => _writes;

  /// The share file: all events, one per line, headed by the review ID.
  String shareText() => [
        '#viruvi $openId',
        for (final e in project.events.values) e.encode(),
        '',
      ].join('\n');

  /// Merges a colleague's share file. Returns the number of new changes.
  Future<int> receive(String text) async {
    final id = RegExp(r'^#viruvi (\w+)').firstMatch(text)?.group(1);
    if (id == null) throw const FormatException('This is not a Viruvi share file.');
    final evs = decodeLines(text).toList();
    if (openId == null) {
      openId = id;
      project = Project.from(decodeLines(await disk.read(id).catchError((_) => '')));
      me = '';
    } else if (openId != id) {
      throw const FormatException('This file belongs to a different review.');
    }
    final n = await absorb(id, evs);
    notifyListeners();
    cloud.opened();
    return n;
  }

  /// Adds changes that came from other people, if [id] is still open.
  Future<int> absorb(String id, Iterable<Ev> evs) async {
    if (openId != id) return 0;
    final fresh = [
      for (final e in evs)
        if (!project.events.containsKey(e.id)) e
    ];
    if (fresh.isEmpty) return 0;
    project.merge(fresh);
    _save('${fresh.map((e) => e.encode()).join('\n')}\n');
    notifyListeners();
    await _writes;
    return fresh.length;
  }
}
