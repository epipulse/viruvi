import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:viruvi/io/google_auth.dart';

/// A small stand-in for the Drive and Sheets APIs.
class FakeGoogle {
  final sheets = <String, Map<String, List<List<String>>>>{};
  final rows = <String, int>{};
  final shared = <String>[];
  final log = <String>[];
  int failNext = 0, writes = 0;
  int _n = 0;

  http.Client client(String email) => MockClient((r) async {
        log.add('${r.method} ${r.url.path}');
        http.Response ok(Object j) => http.Response(jsonEncode(j), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        if (failNext > 0) {
          failNext--;
          return http.Response('{"error":{"message":"busy"}}', 503);
        }
        final p = r.url.path;
        if (p.endsWith('/about')) return ok({'user': {'emailAddress': email, 'displayName': email}});
        if (p.endsWith('/permissions')) {
          shared.add(jsonDecode(r.body)['emailAddress']);
          return ok({});
        }
        if (p == '/drive/v3/files' || p == '/upload/drive/v3/files') {
          final id = 'file${++_n}';
          if (r.body.contains('spreadsheet')) {
            sheets[id] = {'Sheet1': []};
            rows['$id/Sheet1'] = 1000;
          }
          return ok({'id': id});
        }
        final m = RegExp(r'^/v4/spreadsheets/(\w+)(.*)$').firstMatch(p)!;
        final id = m[1]!, tabs = sheets[id]!;
        var rest = Uri.decodeComponent(m[2]!);
        if (rest.isEmpty) {
          return ok({
            'sheets': [
              for (final (i, t) in tabs.keys.indexed)
                {'properties': {'sheetId': i, 'title': t, 'gridProperties': {'rowCount': rows['$id/$t'], 'columnCount': 26}}}
            ]
          });
        }
        if (rest == ':batchUpdate') {
          for (final q in jsonDecode(r.body)['requests']) {
            final add = q['addSheet']?['properties'], up = q['updateSheetProperties']?['properties'];
            if (add != null) {
              tabs[add['title']] = [];
              rows['$id/${add['title']}'] = add['gridProperties']['rowCount'];
            }
            if (up != null) {
              var t = tabs.keys.elementAt(up['sheetId']);
              if (up['title'] != null) {
                tabs[up['title']] = tabs.remove(t)!;
                t = up['title'];
              }
              rows['$id/$t'] = up['gridProperties']['rowCount'];
            }
          }
          return ok({});
        }
        (String, int, int?) range(String s) {
          final x = RegExp(r"^'(.+)'!([A-Z]+)(\d+)(?::[A-Z]+(\d*))?$").firstMatch(s)!;
          return (x[1]!, int.parse(x[3]!), x[4] == null ? int.parse(x[3]!) : int.tryParse(x[4]!));
        }

        void put(String s, List values) {
          writes++;
          final (t, from, _) = range(s);
          if (from + values.length - 1 > rows['$id/$t']!) throw StateError('outside the grid');
          final tab = tabs[t]!;
          for (final (i, v) in values.indexed) {
            while (tab.length < from + i) {
              tab.add([]);
            }
            tab[from + i - 1] = List<String>.from(v);
          }
        }

        if (rest == '/values:batchUpdate') {
          for (final d in jsonDecode(r.body)['data']) {
            put(d['range'], d['values']);
          }
          return ok({});
        }
        rest = rest.substring('/values/'.length);
        if (rest.endsWith(':append')) {
          final (t, _, _) = range(rest.replaceAll(':append', ''));
          final v = jsonDecode(r.body)['values'] as List;
          for (final row in v) {
            for (final c in row) {
              if ((c as String).length > 50000) return http.Response('{"error":{"message":"cell too long"}}', 400);
            }
            tabs[t]!.add(List<String>.from(row));
          }
          rows['$id/$t'] = max(rows['$id/$t']!, tabs[t]!.length);
          return ok({});
        }
        final (t, from, to) = range(rest);
        if (tabs[t] == null) return http.Response('{"error":{"message":"Unable to parse range"}}', 400);
        if (from > rows['$id/$t']!) return http.Response('{"error":{"message":"exceeds grid limits"}}', 400);
        final list = tabs[t]!;
        final skip = RegExp(r"!([A-Z])\d").firstMatch(rest)![1]!.codeUnitAt(0) - 65;
        return ok({
          'values': [
            if (from <= list.length)
              for (final x in list.sublist(from - 1, min(list.length, to ?? list.length))) x.skip(skip).toList()
          ]
        });
      });
}

class FakeAuth implements GoogleAuth {
  List<String> choice = [];
  @override
  bool get available => true;
  @override
  Future<String> token({bool interactive = false, bool fresh = false}) async => 'token';
  @override
  Future<List<String>> pick({String mime = '', String fileId = ''}) async => choice;
  @override
  Future<void> signOut() async {}
}
