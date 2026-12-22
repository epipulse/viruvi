import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../core/models.dart';
import 'google_auth.dart';

class DriveError implements Exception {
  final int status;
  final String message;
  DriveError(this.status, this.message);
  @override
  String toString() => switch (status) {
        403 || 404 => 'Google Drive refused access to this file. Ask the admin to share it with your Gmail, then choose it again. ($message)',
        _ => 'Google Drive error $status: $message',
      };
}

const sheetMime = 'application/vnd.google-apps.spreadsheet';

/// The few Drive and Sheets calls Viruvi needs.
class Drive {
  final GoogleAuth auth;
  final http.Client client;
  final Duration Function(int attempt) wait;
  Drive(this.auth, [http.Client? c, Duration Function(int)? wait])
      : client = c ?? http.Client(),
        wait = wait ?? ((n) => Duration(milliseconds: 1000 * (1 << n) + Random().nextInt(800)));

  Future<Map<String, dynamic>> call(String method, String url,
      {Object? body, Map<String, String> query = const {}, String? type, bool interactive = false}) async {
    var fresh = false;
    for (var n = 0;; n++) {
      final r = http.Request(method, Uri.parse(url).replace(queryParameters: query.isEmpty ? null : query));
      r.headers['Authorization'] = 'Bearer ${await auth.token(interactive: interactive, fresh: fresh)}';
      if (body is Uint8List) {
        r.bodyBytes = body;
        r.headers['Content-Type'] = type!;
      } else if (body != null) {
        r.headers['Content-Type'] = 'application/json; charset=utf-8';
        r.body = jsonEncode(body);
      }
      http.Response x;
      try {
        x = await http.Response.fromStream(await client.send(r).timeout(const Duration(seconds: 120)));
      } on TimeoutException {
        if (n >= 3) throw DriveError(408, 'no answer');
        await Future.delayed(wait(n));
        continue;
      }
      if (x.statusCode < 300) {
        return x.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(utf8.decode(x.bodyBytes)));
      }
      if (x.statusCode == 401 && !fresh) {
        fresh = true;
        continue;
      }
      final busy = x.statusCode == 429 || x.statusCode >= 500 ||
          (x.statusCode == 403 && x.body.contains('ateLimitExceeded'));
      // Repeating an append is safe: every row carries its change ID.
      if (busy && n < 5) {
        await Future.delayed(wait(n));
        continue;
      }
      String m;
      try {
        m = jsonDecode(x.body)['error']['message'];
      } catch (_) {
        m = 'unexpected reply';
      }
      throw DriveError(x.statusCode, m);
    }
  }

  static const _files = 'https://www.googleapis.com/drive/v3/files';
  static const _sheets = 'https://sheets.googleapis.com/v4/spreadsheets';

  /// The Gmail address of the signed-in account, confirmed by Google.
  Future<({String email, String name})> whoAmI({bool interactive = false}) async {
    final u = (await call('GET', 'https://www.googleapis.com/drive/v3/about',
        query: {'fields': 'user(emailAddress,displayName)'}, interactive: interactive))['user'];
    return (email: '${u['emailAddress']}', name: '${u['displayName'] ?? ''}');
  }

  Future<String> createFile(String name, String mime, [String? parent]) async =>
      (await call('POST', _files, body: {
        'name': name, 'mimeType': mime, if (parent != null) 'parents': [parent],
      }))['id'];

  Future<void> share(String fileId, String email) => call(
      'POST', '$_files/$fileId/permissions', query: {'sendNotificationEmail': 'true'},
      body: {'type': 'user', 'role': 'writer', 'emailAddress': email});

  Future<String> uploadPdf(String name, String folder, Uint8List pdf) async {
    const cut = 'viruvi-part-7f3a91';
    final b = BytesBuilder()
      ..add(utf8.encode('--$cut\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
          '${jsonEncode({'name': name, 'parents': [folder]})}\r\n--$cut\r\nContent-Type: application/pdf\r\n\r\n'))
      ..add(pdf)
      ..add(utf8.encode('\r\n--$cut--'));
    return (await call('POST', 'https://www.googleapis.com/upload/drive/v3/files',
        query: {'uploadType': 'multipart'}, body: b.takeBytes(),
        type: 'multipart/related; boundary=$cut'))['id'];
  }

  Future<Map<String, dynamic>> sheetInfo(String id) =>
      call('GET', '$_sheets/$id', query: {'fields': 'properties.title,sheets.properties'});
  Future<List<List<String>>> read(String id, String range) async => [
        for (final r in (await call('GET', '$_sheets/$id/values/${Uri.encodeComponent(range)}'))['values'] ?? const [])
          [for (final c in r) '$c']
      ];
  Future<void> batch(String id, List<Map> requests) =>
      call('POST', '$_sheets/$id:batchUpdate', body: {'requests': requests});
  Future<void> append(String id, String tab, List<List<String>> rows) => call(
      'POST', '$_sheets/$id/values/${Uri.encodeComponent("'$tab'!A1")}:append',
      query: {'valueInputOption': 'RAW', 'insertDataOption': 'INSERT_ROWS'}, body: {'values': rows});
  Future<void> write(String id, List<(String, List<List<String>>)> ranges) =>
      call('POST', '$_sheets/$id/values:batchUpdate', body: {
        'valueInputOption': 'RAW',
        'data': [for (final (r, v) in ranges) {'range': r, 'values': v}],
      });
}

const logTab = 'Log', tabFor = {ta: 'Titles and abstracts', ft: 'Full texts'};
const _header = ['Change ID', 'Part', 'Time (UTC)', 'Person', 'Change', 'Data'];

/// One review kept in one Google Sheet. "Log" gets one row for each change.
/// The other tabs are readable tables rebuilt from it.
class SheetLog {
  final Drive drive;
  final String sheetId, reviewId;
  SheetLog(this.drive, this.sheetId, this.reviewId);

  final have = <String>{}; // changes that are complete in the Sheet
  final _parts = <String, Map<int, String>>{};
  int _row = 2;
  static const cell = 40000; // Google allows 50,000 characters in a cell

  static Future<({String folder, String sheet})> create(Drive d, String name, String reviewId) async {
    final folder = await d.createFile('Viruvi: $name', 'application/vnd.google-apps.folder');
    final sheet = await d.createFile('Viruvi: $name', sheetMime, folder);
    final first = (await d.sheetInfo(sheet))['sheets'][0]['properties']['sheetId'];
    await d.batch(sheet, [
      for (final (i, t) in tabFor.values.indexed)
        {
          'addSheet': {
            'properties': {
              'title': t, 'index': i,
              'gridProperties': {'rowCount': 2, 'columnCount': 16, 'frozenRowCount': 1, 'frozenColumnCount': 2},
            }
          }
        },
      {
        'updateSheetProperties': {
          'properties': {
            'sheetId': first, 'title': logTab,
            'gridProperties': {'rowCount': 2, 'columnCount': 7, 'frozenRowCount': 1},
          },
          'fields': 'title,gridProperties(rowCount,columnCount,frozenRowCount)',
        }
      },
      {
        'addProtectedRange': {
          'protectedRange': {
            'range': {'sheetId': first}, 'warningOnly': true,
            'description': 'Viruvi writes this tab. Changing it can lose decisions.',
          }
        }
      },
    ]);
    await d.write(sheet, [("'$logTab'!A1:G1", [[..._header, 'viruvi:$reviewId']])]);
    return (folder: folder, sheet: sheet);
  }

  /// The review ID stored in a Sheet, or null if Viruvi did not make it.
  static Future<String?> reviewIn(Drive d, String sheet) async {
    try {
      final r = await d.read(sheet, "'$logTab'!G1");
      return RegExp(r'^viruvi:(\w+)$').firstMatch(r.first.first)?.group(1);
    } on DriveError catch (e) {
      if (e.status == 400) return null;
      rethrow;
    } on StateError {
      return null;
    }
  }

  /// Votes and extracted data are scrambled so that nobody sees them by
  /// chance in the Sheet. This is not protection against a determined person.
  Uint8List _mask(String id, Uint8List b) {
    final out = Uint8List(b.length);
    for (var i = 0; i < b.length; i += 32) {
      final k = sha256.convert(utf8.encode('$reviewId/$id/$i')).bytes;
      for (var j = 0; j < 32 && i + j < b.length; j++) {
        out[i + j] = b[i + j] ^ k[j];
      }
    }
    return out;
  }

  static const _hidden = {'decide', 'extract'};
  List<List<String>> rowsFor(Ev e, String person) {
    var s = e.encode();
    if (_hidden.contains(e.type)) s = 'x:${base64Encode(_mask(e.id, utf8.encode(s)))}';
    final n = (s.length / cell).ceil();
    final t = DateTime.fromMillisecondsSinceEpoch(e.ts, isUtc: true).toIso8601String().substring(0, 19);
    return [
      for (var i = 0; i < n; i++)
        [e.id, '${i + 1}/$n', t.replaceFirst('T', ' '), person, e.type, s.substring(i * cell, min(s.length, (i + 1) * cell))]
    ];
  }

  Ev? _take(List<String> r) {
    if (r.length < 6 || have.contains(r[0])) return null;
    final m = RegExp(r'^(\d+)/(\d+)$').firstMatch(r[1]);
    if (m == null) return null;
    final p = _parts.putIfAbsent(r[0], () => {}), n = int.parse(m[2]!);
    p[int.parse(m[1]!)] = r[5];
    if (n < 1 || p.length < n) return null;
    try {
      var s = [for (var i = 1; i <= n; i++) p[i]!].join();
      if (s.startsWith('x:')) s = utf8.decode(_mask(r[0], base64Decode(s.substring(2))));
      final e = Ev.decode(s);
      if (e.id != r[0]) return null;
      _parts.remove(r[0]);
      have.add(e.id);
      return e;
    } catch (_) {
      return null; // a row someone edited by hand; the author's app sends it again
    }
  }

  /// Reads rows added since the last call. [known] lets the first call skip
  /// the data of changes that are already on this device.
  Future<List<Ev>> pull(Set<String> known) async {
    final out = <Ev>[];
    if (_row == 2 && known.isNotEmpty) {
      final ids = await drive.read(sheetId, "'$logTab'!A2:B");
      final seen = <String, Set<String>>{};
      for (final r in ids) {
        if (r.length < 2 || !known.contains(r[0])) break;
        final parts = seen.putIfAbsent(r[0], () => {})..add(r[1]);
        if (parts.length == int.tryParse(r[1].split('/').last)) have.add(r[0]);
        _row++;
      }
    }
    while (true) {
      final info = await drive.sheetInfo(sheetId);
      final rows = (info['sheets'] as List).map((s) => s['properties']).firstWhere((s) => s['title'] == logTab,
          orElse: () => throw const FormatException('The Log tab is missing from the Sheet. Restore it from the version history.'))['gridProperties']['rowCount'] as int;
      if (_row > rows) break;
      final got = await drive.read(sheetId, "'$logTab'!A$_row:F${min(rows, _row + 199)}");
      if (got.isEmpty) break;
      for (final r in got) {
        final e = _take(r);
        if (e != null) out.add(e);
      }
      _row += got.length;
    }
    return out;
  }

  Future<void> push(Iterable<Ev> evs, String Function(String id) name) async {
    var rows = <List<String>>[], ids = <String>[], size = 0;
    Future<void> go() async {
      if (rows.isEmpty) return;
      await drive.append(sheetId, logTab, rows);
      have.addAll(ids);
      rows = [];
      ids = [];
      size = 0;
    }

    for (final e in evs) {
      if (have.contains(e.id)) continue;
      for (final r in rowsFor(e, name(e.actor))) {
        if (size + r[5].length > 1500000 || rows.length >= 1000) await go();
        rows.add(r);
        size += r[5].length + 100;
      }
      ids.add(e.id);
    }
    await go();
  }

  /// Makes a tab match [table], writing only the rows that changed.
  Future<int> writeTable(String tab, List<List<String>> table) async {
    final info = await drive.sheetInfo(sheetId);
    final props = (info['sheets'] as List).map((s) => s['properties']).where((s) => s['title'] == tab).firstOrNull;
    if (props == null) return 0; // the team removed this tab
    final cols = table.first.length, g = props['gridProperties'];
    if (g['rowCount'] < table.length + 1 || g['columnCount'] < cols) {
      await drive.batch(sheetId, [
        {
          'updateSheetProperties': {
            'properties': {
              'sheetId': props['sheetId'],
              'gridProperties': {'rowCount': max<int>(g['rowCount'], table.length + 1), 'columnCount': max<int>(g['columnCount'], cols)},
            },
            'fields': 'gridProperties(rowCount,columnCount)',
          }
        }
      ]);
    }
    final old = await drive.read(sheetId, "'$tab'!A1:${column(max<int>(g['columnCount'], cols))}");
    String key(List<String> r) {
      final x = [...r];
      while (x.isNotEmpty && x.last.isEmpty) {
        x.removeLast();
      }
      return x.join('\u0001');
    }

    final width = max(cols, old.fold(0, (a, r) => max(a, r.length)));
    final changes = <(String, List<List<String>>)>[];
    for (var i = 0; i < max(old.length, table.length); i++) {
      final now = i < table.length ? table[i] : const <String>[];
      if (i < old.length && key(old[i]) == key(now)) continue;
      changes.add(("'$tab'!A${i + 1}", [[
        for (var c = 0; c < width; c++) c < now.length ? (now[c].length > 45000 ? now[c].substring(0, 45000) : now[c]) : ''
      ]]));
    }
    for (var i = 0; i < changes.length; i += 500) {
      await drive.write(sheetId, changes.sublist(i, min(changes.length, i + 500)));
    }
    return changes.length;
  }

  static String column(int n) {
    var s = '';
    for (; n > 0; n = (n - 1) ~/ 26) {
      s = String.fromCharCode(65 + (n - 1) % 26) + s;
    }
    return s;
  }
}
