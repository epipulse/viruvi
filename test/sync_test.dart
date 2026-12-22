import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:viruvi/core/models.dart';
import 'package:viruvi/io/disk_io.dart';
import 'package:viruvi/io/drive.dart';
import 'package:viruvi/io/platform.dart';
import 'package:viruvi/store.dart';
import 'fake_google.dart';

Store device(FakeGoogle g, String email, [FakeAuth? auth]) {
  final d = Directory.systemTemp.createTempSync('viruvi');
  addTearDown(() => d.deleteSync(recursive: true));
  final s = Store(Disk(d));
  s.cloud.auth = auth ?? FakeAuth();
  s.cloud.drive = Drive(s.cloud.auth, g.client(email), (_) => Duration.zero);
  addTearDown(s.cloud.closed);
  return s;
}

Future<void> settle(Store s) async {
  while (s.cloud.busy) {
    await Future.delayed(const Duration(milliseconds: 5));
  }
  await s.cloud.sync();
}

void main() {
  test('decisions from two people come back through one Sheet', () async {
    final g = FakeGoogle();
    final admin = device(g, 'admin@example.com');
    await admin.create('My review', 'Q', 'Asha', '');
    final other = newId();
    admin.send('author', {'id': other, 'name': 'Ravi', 'email': 'Ravi@example.com', 'team': 'Team 2', 'roles': ['reviewer']});
    final recs = [for (var i = 0; i < 300; i++) Rec(title: 'Study $i', abstract_: 'word ' * 60, source: 'PubMed', batch: 'b')];
    admin.send('import', {'id': 'b', 'source': 'PubMed', 'kind': 'database', 'records': [for (final r in recs) r.toJson()]});
    admin.send('assign', {'stage': ta, 'map': {for (final r in recs) r.id: [admin.me, other]}});
    await admin.cloud.createSheet();
    await settle(admin);
    expect(admin.cloud.status, '');
    expect(await admin.cloud.shareWith([admin.project.authors[other]!]), isEmpty);
    expect(g.shared, ['Ravi@example.com']);

    final auth = FakeAuth()..choice = [admin.project.sheetId];
    final ravi = device(g, 'ravi@example.com', auth);
    await ravi.cloud.joinFromDrive();
    await settle(ravi);
    expect(ravi.cloud.status, '');
    expect(ravi.me, other, reason: 'found by the Gmail address');
    expect(ravi.project.records.length, 300);
    expect(ravi.cloud.mayBe(ravi.project.authors[admin.me]!), false);

    final a = recs[0].id, b = recs[1].id;
    ravi.send('decide', {'stage': ta, 'rid': a, 'value': 'exclude'});
    admin.send('decide', {'stage': ta, 'rid': a, 'value': 'include'});
    admin.send('decide', {'stage': ta, 'rid': b, 'value': 'include'});
    g.failNext = 2; // Google is busy for a moment
    await settle(ravi);
    await settle(admin);
    await settle(ravi);
    expect(admin.project.status(ta, a), Status.conflict);
    expect(ravi.project.status(ta, a), Status.conflict);
    expect(ravi.project.events.length, admin.project.events.length);

    final log = g.sheets[admin.project.sheetId]![logTab]!;
    expect(log.length - 1, greaterThanOrEqualTo(admin.project.events.length));
    final vote = log.firstWhere((r) => r[4] == 'decide');
    expect(vote[5].contains('exclude'), false, reason: 'votes are not readable in the log');

    // The readable tab has one row per article, with open votes hidden.
    admin.cloud.opened();
    await settle(admin);
    final t = g.sheets[admin.project.sheetId]![tabFor[ta]]!;
    expect(t.length, 301);
    int col(String n) => t.first.indexOf(n);
    final ra = t.firstWhere((r) => r[0] == a), rb = t.firstWhere((r) => r[0] == b);
    expect(ra[col('Asha')], 'include');
    expect(ra[col('Ravi (Team 2)')], 'exclude');
    expect(ra[col('Team 2: completed')], 'yes');
    expect(ra[col('Conflict')], 'yes');
    expect(rb[col('Asha')], 'voted');
    expect(rb[col('Ravi (Team 2)')], 'waiting');
    // Nothing is written when nothing changed.
    final w = g.writes;
    admin.cloud.opened();
    await settle(admin);
    expect(g.writes, w);
  });

  test('a phone syncs with the PC over Wi-Fi, encrypted', () async {
    final g = FakeGoogle();
    final pc = device(g, ''), phone = device(g, '');
    await pc.create('Wi-Fi review', '', 'Asha', '');
    final other = newId();
    pc.send('author', {'id': other, 'name': 'Ravi', 'roles': ['reviewer']});
    final r = Rec(title: 'Secret title', source: 'PubMed', batch: 'b');
    pc.send('import', {'id': 'b', 'source': 'PubMed', 'kind': 'database', 'records': [r.toJson()]});
    pc.send('assign', {'stage': ta, 'map': {r.id: [pc.me, other]}});
    await pc.cloud.startHost();
    expect(pc.cloud.hostAddresses, isNotEmpty);
    final address = '127.0.0.1:${pc.cloud.hostAddresses.first.split(':').last}';

    await expectLater(phone.cloud.joinWifi(address, 'AAAA-AAAA-AAAA'), throwsFormatException);
    await phone.cloud.joinWifi(address, pc.cloud.hostCode.toLowerCase());
    await settle(phone);
    expect(phone.project.name, 'Wi-Fi review');
    phone.setMe(other);
    phone.send('decide', {'stage': ta, 'rid': r.id, 'value': 'include'});
    await settle(phone);
    expect(pc.project.stages[ta]!.decisions[r.id]![other]!.value, 'include');

    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 test'));
    await pc.cloud.attachPdf(r.id, pdf);
    await settle(phone);
    expect(await phone.cloud.getPdf(r.id), pdf);
    await expectLater(pc.cloud.attachPdf(r.id, Uint8List.fromList([1, 2, 3, 4, 5, 6])), throwsFormatException);

    // Someone without the code gets nothing.
    final x = await http.post(Uri.parse('http://$address/viruvi'), body: '{"op":"sync"}');
    expect(x.statusCode, 403);
    await pc.cloud.stopHost();
    await phone.cloud.sync();
    expect(phone.cloud.status, isNotEmpty);
  });

  test('secrets are protected by Windows', () async {
    final x = await seal('my-key');
    expect(x.contains('my-key'), false);
    expect(await unseal(x), 'my-key');
  }, skip: !Platform.isWindows);
}
