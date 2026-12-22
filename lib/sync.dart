import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'core/models.dart';
import 'core/team.dart';
import 'io/ai_client.dart';
import 'io/drive.dart';
import 'io/google_auth.dart';
import 'io/lan_api.dart';
import 'io/platform.dart';
import 'store.dart';

String plain(Object e) => e is FormatException
    ? e.message
    : e is http.ClientException || '$e'.contains('SocketException') || e is TimeoutException
        ? 'No connection. Your work is saved here and will be sent later.'
        : '$e'.replaceFirst('Exception: ', '');

/// Keeps the open review in step with a Google Sheet, with a PC on the same
/// Wi-Fi, or both. Works offline: unsent changes go out at the next chance.
class Cloud {
  final Store s;
  late GoogleAuth auth = PlatformGoogleAuth(_loadToken, _saveToken);
  late Drive drive = Drive(auth);
  Cloud(this.s);

  String get email => s.prefs['email'] ?? '';
  bool get signedIn => email.isNotEmpty;
  String status = '';
  DateTime? lastSync;
  bool busy = false;
  SheetLog? _log;
  Timer? _timer, _soon;
  DateTime _tableAt = DateTime(0);
  int _tableEvents = -1;

  Future<String?> _loadToken() async {
    final t = s.prefs['google'];
    try {
      return t == null ? null : await unseal(t);
    } catch (_) {
      return null; // sealed by another Windows user or device
    }
  }

  Future<void> _saveToken(String? t) async {
    t == null ? s.prefs.remove('google') : s.prefs['google'] = await seal(t);
    await s.savePrefs();
  }

  // ---- life cycle ---------------------------------------------------------

  bool get _active => s.openId != null && ((signedIn && s.project.sheetId.isNotEmpty) || lan != null);

  void opened() {
    if (_log != null && _log!.reviewId != s.openId) _log = null;
    if (lan != null && lan!.review != s.openId) lan = null;
    _tableEvents = -1;
    _tableAt = DateTime(0);
    _identify();
    if (!_active) return;
    _timer ??= Timer.periodic(const Duration(seconds: 45), (_) => sync());
    unawaited(sync());
  }

  void closed() {
    _timer?.cancel();
    _soon?.cancel();
    _timer = _soon = null;
    _log = null;
    lan = null;
    status = '';
    lastSync = null;
    unawaited(stopHost());
  }

  /// Sends a change a few seconds after the last vote, to save requests.
  void soon() {
    if (!_active) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 4), sync);
  }

  /// Picks the author whose email Google confirmed.
  void _identify() {
    if (!signedIn || s.me.isNotEmpty) return;
    final a = s.project.activeAuthors.where((a) => a.email.toLowerCase() == email.toLowerCase()).firstOrNull;
    if (a != null) s.setMe(a.id);
  }

  /// An author with a Gmail address can be used only by that Gmail account.
  bool mayBe(Author a) => !signedIn || a.email.isEmpty || a.email.toLowerCase() == email.toLowerCase();

  // ---- Google -------------------------------------------------------------

  Future<void> signIn() async {
    final w = await drive.whoAmI(interactive: true);
    s.prefs['email'] = w.email;
    await s.savePrefs();
    s.changed();
    opened();
  }

  Future<void> signOut() async {
    await auth.signOut();
    s.prefs.remove('email');
    await s.savePrefs();
    _log = null;
    status = '';
    s.changed();
  }

  /// Creates the review's folder and Sheet in the admin's own Drive.
  Future<void> createSheet() async {
    if (!signedIn) await signIn();
    final a = s.author!;
    if (a.email.isEmpty) {
      s.send('author', {'id': a.id, 'name': a.name, 'email': email, 'team': a.team, 'roles': a.roles.toList(), 'active': true});
    }
    final r = await SheetLog.create(drive, s.project.name, s.openId!);
    s.send('drive', {'sheet': r.sheet, 'folder': r.folder});
    opened();
  }

  /// Gives co-authors edit access. Google emails them the link.
  Future<Map<String, String>> shareWith(Iterable<Author> people) async {
    final failed = <String, String>{};
    for (final a in people) {
      try {
        await drive.share(s.project.folderId, a.email);
      } catch (e) {
        failed[a.name] = plain(e);
      }
    }
    return failed;
  }

  /// A co-author chooses the shared Sheet once. Google then lets Viruvi use it.
  Future<void> joinFromDrive() async {
    if (!signedIn) await signIn();
    final ids = await auth.pick(mime: sheetMime);
    if (ids.isEmpty) throw const FormatException('No Sheet was chosen.');
    final review = await SheetLog.reviewIn(drive, ids.first);
    if (review == null) throw const FormatException('That Sheet was not made by Viruvi. Choose the one named "Viruvi: ...".');
    final log = SheetLog(drive, ids.first, review);
    final exists = (await s.disk.list()).contains(review);
    if (exists) {
      await s.open(review);
    } else {
      final evs = await log.pull(const {});
      if (evs.isEmpty) throw const FormatException('This Sheet is still empty. Ask the admin to open the review once, then try again.');
      await s.disk.append(review, '${evs.map((e) => e.encode()).join('\n')}\n');
      await s.open(review);
    }
    await sync();
    await s.refresh();
  }

  /// Asks Google again for access to this review's Sheet.
  Future<void> repairAccess() async {
    await auth.pick(mime: sheetMime, fileId: s.project.sheetId);
    _log = null;
    await sync();
  }

  Future<void> sync() async {
    if (busy || !_active) return;
    busy = true;
    s.changed();
    final id = s.openId!;
    try {
      await s.flush();
      if (lan != null) await _syncLan(id);
      if (signedIn && s.project.sheetId.isNotEmpty && s.openId == id) await _syncSheet(id);
      if (s.openId == id) {
        lastSync = DateTime.now();
        status = '';
      }
    } catch (e) {
      if (s.openId == id) status = plain(e);
    }
    busy = false;
    if (s.openId != null) _identify();
    s.changed();
  }

  Future<void> _syncSheet(String id) async {
    if (_log?.sheetId != s.project.sheetId) _log = SheetLog(drive, s.project.sheetId, id);
    final log = _log!;
    await s.absorb(id, await log.pull(s.project.events.keys.toSet()));
    if (s.openId != id) return;
    final evs = s.project.events.values.toList()..sort((a, b) => a.ts.compareTo(b.ts));
    await log.push(evs, (a) => s.project.authors[a]?.name ?? 'Unknown');
    if (s.openId != id) return;
    // Admins also check every 5 minutes, in case two apps wrote at once.
    final age = DateTime.now().difference(_tableAt);
    final changed = _tableEvents != s.project.events.length;
    if ((changed && age > const Duration(seconds: 40)) || (s.isAdmin && age > const Duration(minutes: 5))) {
      final n = s.project.events.length;
      for (final st in [ta, ft]) {
        await log.writeTable(tabFor[st]!, decisionTable(s.project, st));
      }
      _tableAt = DateTime.now();
      _tableEvents = n;
    }
  }

  // ---- Wi-Fi --------------------------------------------------------------

  LanServer? _server;
  LanCipher? _cipher;
  String hostCode = '';
  List<String> hostAddresses = [];
  bool get hosting => _server != null;
  LanClient? lan;

  Future<void> startHost() async {
    await stopHost();
    final salt = LanCipher.newSalt();
    hostCode = LanCipher.newCode();
    _cipher = await LanCipher.from(hostCode, salt);
    final srv = LanServer(() => {'viruvi': 1, 'salt': base64Encode(salt)}, (b) async {
      final c = _cipher!;
      return c.lock(await answer(await c.unlock(b, 'ask')), 'reply');
    });
    hostAddresses = await srv.start();
    _server = srv;
    s.changed();
  }

  Future<void> stopHost() async {
    final srv = _server;
    _server = null;
    hostCode = '';
    hostAddresses = [];
    await srv?.stop();
  }

  /// Answers one request from a paired phone.
  Future<Map<String, dynamic>> answer(Map<String, dynamic> q) async {
    final id = s.openId;
    if (id == null) return {'error': 'No review is open on the PC.'};
    if (q['review'] != null && q['review'] != id) {
      return {'error': 'The PC has a different review open.'};
    }
    switch (q['op']) {
      case 'sync':
        final theirs = Set<String>.from(q['ids'] ?? const []);
        final mine = s.project.events;
        return {
          'review': id,
          'events': [for (final e in mine.values) if (!theirs.contains(e.id)) e.encode()],
          'want': [for (final x in theirs) if (!mine.containsKey(x)) x],
        };
      case 'push':
        final n = await s.absorb(id, [for (final e in q['events']) Ev.decode(e)]);
        if (n > 0) soon();
        return {'added': n};
      case 'pdf':
        final b = await s.disk.readPdf(id, q['rid']);
        return {'pdf': b == null ? null : base64Encode(b)};
      case 'putpdf':
        if (!s.project.records.containsKey(q['rid'])) return {'error': 'Unknown article.'};
        await s.disk.savePdf(id, q['rid'], base64Decode(q['pdf']));
        return {};
    }
    return {'error': 'Update Viruvi on both devices.'};
  }

  Future<void> joinWifi(String address, String code) async {
    final c = await LanClient.connect(address, code);
    final r = await c.ask({'op': 'sync', 'review': s.openId, 'ids': s.project.events.keys.toList()});
    final id = c.review = r['review'] as String;
    final evs = [for (final e in r['events']) Ev.decode(e)];
    if (s.openId == null) {
      final have = {for (final e in Store.decodeLines((await s.disk.list()).contains(id) ? await s.disk.read(id) : '')) e.id};
      final fresh = [for (final e in evs) if (!have.contains(e.id)) e.encode()];
      if (fresh.isNotEmpty) await s.disk.append(id, '${fresh.join('\n')}\n');
      await s.open(id);
      await s.refresh();
    }
    lan = c;
    opened();
    await sync();
  }

  Future<void> _syncLan(String id) async {
    final c = lan!;
    final r = await c.ask({'op': 'sync', 'review': id, 'ids': s.project.events.keys.toList()});
    await s.absorb(id, [for (final e in r['events']) Ev.decode(e)]);
    final want = Set<String>.from(r['want']);
    if (want.isEmpty || s.openId != id) return;
    await c.ask({
      'op': 'push', 'review': id,
      'events': [for (final e in s.project.events.values) if (want.contains(e.id)) e.encode()],
    });
  }

  // ---- PDFs ---------------------------------------------------------------

  static const onDevice = 'device';

  Future<void> attachPdf(String rid, Uint8List pdf) async {
    if (pdf.length < 5 || String.fromCharCodes(pdf.take(4)) != '%PDF') {
      throw const FormatException('That file is not a PDF.');
    }
    final id = s.openId!;
    await s.disk.savePdf(id, rid, pdf);
    var path = onDevice;
    if (signedIn && s.project.folderId.isNotEmpty) {
      final r = s.project.rec(rid);
      final t = r.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ');
      final f = await drive.uploadPdf('${r.year} ${t.length > 90 ? t.substring(0, 90) : t}.pdf', s.project.folderId, pdf);
      path = 'https://drive.google.com/file/d/$f/view';
    }
    if (lan != null) await lan!.ask({'op': 'putpdf', 'review': id, 'rid': rid, 'pdf': base64Encode(pdf)});
    if (s.openId == id) s.send('pdf', {'rid': rid, 'path': path});
  }

  /// The PDF from this device, or from the PC over Wi-Fi.
  Future<Uint8List?> getPdf(String rid) async {
    final id = s.openId!;
    final b = await s.disk.readPdf(id, rid);
    if (b != null || lan == null) return b;
    final x = (await lan!.ask({'op': 'pdf', 'review': id, 'rid': rid}))['pdf'];
    if (x == null) return null;
    final got = base64Decode(x);
    await s.disk.savePdf(id, rid, got);
    return got;
  }

  // ---- AI settings (this device only) --------------------------------------

  Future<AiConfig> aiConfig() async {
    final a = s.prefs['ai'] as Map? ?? const {};
    var key = '';
    try {
      if (a['key'] != null) key = await unseal(a['key']);
    } catch (_) {}
    return AiConfig(a['provider'] ?? 'gemini', a['model'] ?? '', key: key, host: a['host'] ?? 'http://localhost:11434');
  }

  Future<void> saveAi(AiConfig c) async {
    s.prefs['ai'] = {
      'provider': c.provider, 'model': c.model, 'host': c.host,
      if (c.key.isNotEmpty) 'key': await seal(c.key),
    };
    await s.savePrefs();
  }
}

/// The phone's side of Wi-Fi sync.
class LanClient {
  final Uri url;
  final LanCipher cipher;
  String? review;
  LanClient(this.url, this.cipher);

  static Future<LanClient> connect(String address, String code) async {
    final m = RegExp(r'^(?:http://)?([\w.-]+?)(?::(\d+))?/?$').firstMatch(address.trim());
    if (m == null) throw const FormatException('Enter the address shown on the PC, for example 192.168.1.5:8787.');
    final url = Uri(scheme: 'http', host: m[1], port: int.parse(m[2] ?? '8787'), path: '/viruvi');
    try {
      final r = await http.get(url).timeout(const Duration(seconds: 10));
      final j = jsonDecode(r.body);
      if (j['viruvi'] != 1) throw const FormatException();
      return LanClient(url, await LanCipher.from(code, base64Decode(j['salt'])));
    } catch (_) {
      throw const FormatException('The PC was not found. Check that both devices use the same Wi-Fi and that Windows Firewall allows Viruvi.');
    }
  }

  Future<Map<String, dynamic>> ask(Map<String, dynamic> q) async {
    http.Response r;
    try {
      r = await http.post(url, body: await cipher.lock(q, 'ask')).timeout(const Duration(minutes: 2));
    } on Exception {
      throw const FormatException('The PC is not answering. Changes will be sent when it is back.');
    }
    if (r.statusCode == 403 || r.statusCode == 404) throw const FormatException('The pairing code is wrong or has expired. Connect again.');
    if (r.statusCode != 200) throw FormatException('The PC answered ${r.statusCode}.');
    final j = await cipher.unlock(r.bodyBytes, 'reply');
    if (j['error'] != null) throw FormatException(j['error']);
    return j;
  }
}
