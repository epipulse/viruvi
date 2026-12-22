import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viruvi/core/guide.dart';
import 'package:viruvi/core/models.dart';
import 'package:viruvi/io/disk_io.dart' as io;
import 'package:viruvi/io/disk_web.dart' as mem;
import 'package:viruvi/main.dart';
import 'package:viruvi/store.dart';
import 'package:viruvi/ui/common.dart';

/// Keeps files in memory so widget tests do not wait for the disk.
class MemDisk extends mem.Disk {}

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
        final nav = find.byKey(const Key('nav'));
        final item = find.descendant(of: nav, matching: find.widgetWithText(ListTile, page));
        final list = find.descendant(of: nav, matching: find.byType(Scrollable)).first;
        t.state<ScrollableState>(list).position.jumpTo(0);
        await t.pumpAndSettle();
        await t.scrollUntilVisible(item, 120, scrollable: list);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      for (final p in ['Setup', 'Protocol', 'Search', 'Authors', 'Share', 'Import', 'Assign', 'Duplicates', 'Conflicts', 'AI', 'Performance', 'Agreement', 'PRISMA', 'Extract', 'Analysis', 'Certainty', 'Report', 'Guide', 'References', 'Overview', 'Screen']) {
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

  for (final w in [1280.0, 390.0]) {
    testWidgets('meta-analysis only, ${w.toInt()} wide', (t) async {
      debugDefaultTargetPlatformOverride = w > 800 ? TargetPlatform.windows : TargetPlatform.android;
      t.view.physicalSize = Size(w, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = Store(MemDisk());
      await t.pumpWidget(ViruviApp(s));
      await t.runAsync(() => s.create('MA', '', 'Ann', '', startAt: 'meta'));
      await t.pumpAndSettle();
      expect(find.text('Add an outcome to begin.'), findsOneWidget);
      await t.tap(find.text('Add outcome'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Death');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      for (final (n, v) in [('Kumar et al.', ['4', '100', '9', '100']), ('Devi et al.', ['12', '150', '20', '148'])]) {
        await t.tap(find.text('Add study data'));
        await t.pumpAndSettle();
        final f = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
        await t.enterText(f.at(0), n);
        await t.enterText(f.at(3), 'x'); // a mistake is caught
        await t.tap(find.text('Save'));
        await t.pumpAndSettle();
        expect(find.text('Enter a number in every box.'), findsOneWidget);
        for (var i = 0; i < 4; i++) {
          await t.enterText(f.at(3 + i), v[i]);
        }
        await t.ensureVisible(find.text('Save'));
        await t.tap(find.text('Save'));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('2 studies'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Customise'), 150, scrollable: find.descendant(of: find.byType(PageBody), matching: find.byType(Scrollable)).first);
      await t.tap(find.text('Customise'));
      await t.pumpAndSettle();
      expect(t.takeException(), null);
      await t.scrollUntilVisible(find.text('Funnel plot'), -150, scrollable: find.descendant(of: find.byType(PageBody), matching: find.byType(Scrollable)).first);
      await t.tap(find.text('Funnel plot'));
      await t.pumpAndSettle();
      expect(t.takeException(), null);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
