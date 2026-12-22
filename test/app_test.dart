import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viruvi/core/guide.dart';
import 'package:viruvi/core/models.dart';
import 'package:viruvi/io/disk_io.dart' as io;
import 'package:viruvi/io/disk_api.dart';
import 'package:viruvi/main.dart';
import 'package:viruvi/store.dart';
import 'package:viruvi/ui/common.dart';

/// Keeps files in memory so widget tests do not wait for the disk.
class MemDisk implements DiskApi {
  final f = <String, String>{};
  @override
  Future<List<String>> list() async => f.keys.toList();
  @override
  Future<String> read(String id) async => f[id]!;
  @override
  Future<void> append(String id, String t) async => f[id] = (f[id] ?? '') + t;
  @override
  Future<void> delete(String id) async => f.remove(id);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Refs.load();
  });

  test('every citation used in the guide exists', () {
    for (final g in guide) {
      for (final k in g.cite) {
        expect(Refs.all.containsKey(k), true, reason: '${g.title}: $k');
      }
    }
  });

  test('a review survives closing the app and a cut-off last line', () async {
    final dir = await Directory.systemTemp.createTemp('viruvi_test');
    addTearDown(() => dir.delete(recursive: true));
    final s = Store(io.Disk(dir));
    await s.create('My review', 'Q', 'Ann', '');
    final id = s.openId!;
    s.send('project', {'criteria': 'தமிழ் text'});
    await s.flush();
    await io.Disk(dir).append(id, '{"id":"broken');
    final again = Store(io.Disk(dir));
    await again.open(id);
    expect([again.project.name, again.project.criteria, again.isAdmin], ['My review', 'தமிழ் text', true]);
  });

  test('share file reaches a colleague and comes back', () async {
    final a = Store(MemDisk());
    await a.create('R', '', 'Ann', '');
    a.send('author', {'id': 'B', 'name': 'Bob', 'roles': ['reviewer']});
    final b = Store(MemDisk());
    await b.receive(a.shareText());
    b.setMe('B');
    b.send('label', {'rid': 'x', 'label': 'Hi', 'on': true});
    expect(await a.receive(b.shareText()), 1);
    expect(a.project.labels['x'], {'Hi'});
    expect(() => a.receive('nonsense'), throwsFormatException);
  });

  for (final (size, os) in [(const Size(1280, 800), TargetPlatform.windows), (const Size(700, 800), TargetPlatform.windows), (const Size(390, 800), TargetPlatform.android)]) {
    testWidgets('pages open and votes work: ${os.name}, ${size.width.toInt()} wide', (t) async {
      debugDefaultTargetPlatformOverride = os;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = Store(MemDisk());
      await t.pumpWidget(ViruviApp(s));
      await t.tap(find.text('Try the sample review'));
      await t.pumpAndSettle();
      Future<void> open(String page) async {
        if (size.width < 840) {
          await t.tap(find.byTooltip('Open navigation menu'));
          await t.pumpAndSettle();
        }
        await t.tap(find.descendant(of: find.byKey(const Key('nav')), matching: find.text(page)));
        await t.pumpAndSettle();
      }

      for (final p in ['Setup', 'Authors', 'Import', 'Assign', 'Duplicates', 'Conflicts', 'Agreement', 'PRISMA', 'Guide', 'References', 'Overview', 'Screen']) {
        await open(p);
        expect(t.takeException(), null, reason: p);
        // Nothing the user must press may sit past the screen edge.
        for (final b in [find.byTooltip('Close review'), find.bySubtype<ButtonStyleButton>()]) {
          for (final e in b.evaluate()) {
            final r = t.getRect(find.byElementPredicate((x) => x == e));
            expect(r.left >= 0 && r.right <= size.width, true, reason: '$p: $r');
          }
        }
      }
      final before = s.project.decidedCount(ta, s.me);
      final target = s.project.queue(ta, s.me)[1];
      await t.sendKeyEvent(LogicalKeyboardKey.keyI);
      await t.pumpAndSettle();
      expect(s.project.decidedCount(ta, s.me), before + 1);
      await t.drag(find.byType(Dismissible), const Offset(-900, 0));
      await t.pumpAndSettle();
      expect(s.project.decidedCount(ta, s.me), before + 2);
      expect(s.project.stages[ta]!.decisions[target]![s.me]!.value, 'exclude');
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
