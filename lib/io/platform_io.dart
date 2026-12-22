import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'google_auth.dart';
import 'lan_api.dart';

const _channel = MethodChannel('viruvi/android');

// ---- secrets on this device ------------------------------------------------

final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptC = Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>,
    Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _CryptD = int Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>,
    Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);

/// Windows data protection: only this Windows user can read the result.
Uint8List _dpapi(Uint8List input, bool protect) {
  final f = DynamicLibrary.open('crypt32.dll').lookupFunction<_CryptC, _CryptD>(
      protect ? 'CryptProtectData' : 'CryptUnprotectData');
  final free = DynamicLibrary.open('kernel32.dll').lookupFunction<
      Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree');
  return using((arena) {
    final data = arena<Uint8>(max(1, input.length))..asTypedList(input.length).setAll(0, input);
    final a = arena<_Blob>(), b = arena<_Blob>();
    a.ref
      ..size = input.length
      ..data = data;
    if (f(a, nullptr, nullptr, nullptr, nullptr, 1, b) == 0) {
      throw const FileSystemException('Windows could not protect this setting.');
    }
    final out = Uint8List.fromList(b.ref.data.asTypedList(b.ref.size));
    free(b.ref.data.cast());
    return out;
  });
}

Future<String> seal(String s) async {
  if (Platform.isWindows) return base64Encode(_dpapi(utf8.encode(s), true));
  if (Platform.isAndroid) return (await _channel.invokeMethod<String>('seal', s))!;
  throw UnsupportedError('Secrets cannot be stored on this system.');
}

Future<String> unseal(String s) async {
  if (Platform.isWindows) return utf8.decode(_dpapi(base64Decode(s), false));
  if (Platform.isAndroid) return (await _channel.invokeMethod<String>('unseal', s))!;
  throw UnsupportedError('Secrets cannot be stored on this system.');
}

Future<void> openPdf(String path) async {
  if (Platform.isAndroid) {
    await _channel.invokeMethod('openPdf', path);
  } else if (!await launchUrl(Uri.file(path))) {
    throw const FileSystemException('No app on this computer can open PDF files.');
  }
}

bool get canHostWifi => Platform.isWindows;

// ---- Google sign-in --------------------------------------------------------

const _clientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID',
    defaultValue: '90445437151-l5vj636348aib5rgq8jiho4aqf226ki1.apps.googleusercontent.com');
// Added by the release build. Google does not treat it as confidential for
// desktop apps, but it is kept out of the public source.
const _clientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

class PlatformGoogleAuth implements GoogleAuth {
  final Future<String?> Function() load;
  final Future<void> Function(String?) save;
  PlatformGoogleAuth(this.load, this.save);

  String? _token;
  DateTime _until = DateTime(0);

  @override
  bool get available =>
      Platform.isAndroid || (Platform.isWindows && _clientSecret.isNotEmpty);

  @override
  Future<String> token({bool interactive = false, bool fresh = false}) async {
    if (!fresh && _token != null && DateTime.now().isBefore(_until)) return _token!;
    final old = _token;
    _token = null;
    if (Platform.isAndroid) {
      if (fresh && old != null) await _channel.invokeMethod('clearToken', old);
      final r = await _android({'interactive': interactive});
      return _keep(r['token'] as String, 3000);
    }
    final refresh = await load();
    if (refresh != null) {
      final r = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
        'client_id': _clientId, 'client_secret': _clientSecret,
        'refresh_token': refresh, 'grant_type': 'refresh_token',
      }).timeout(const Duration(seconds: 30));
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body);
        return _keep(j['access_token'], j['expires_in'] - 300);
      }
      if (r.statusCode != 400) throw HttpException('Google sign-in is not answering (${r.statusCode}).');
      await save(null); // access was withdrawn or has expired
    }
    if (!interactive) throw NeedsSignIn();
    await _desktop({});
    return _token!;
  }

  String _keep(String t, int seconds) {
    _until = DateTime.now().add(Duration(seconds: seconds));
    return _token = t;
  }

  Future<Map> _android(Map<String, dynamic> args) async {
    try {
      return (await _channel.invokeMethod<Map>('authorize', args))!;
    } on PlatformException catch (e) {
      if (e.code == 'needs_ui') throw NeedsSignIn();
      throw FormatException(e.code == 'cancelled'
          ? 'Google sign-in was cancelled.'
          : 'Google sign-in failed: ${e.message}');
    }
  }

  @override
  Future<List<String>> pick({String mime = '', String fileId = ''}) async {
    if (Platform.isAndroid) {
      final r = await _android({'interactive': true, 'pick': true, 'mime': mime, 'fileId': fileId});
      _keep(r['token'] as String, 3000);
      return _ids(r['picked'] as String?);
    }
    return _ids(await _desktop({
      'trigger_onepick': 'true',
      if (mime.isNotEmpty) 'mimetypes': mime,
      if (fileId.isNotEmpty) 'file_ids': fileId,
    }));
  }

  static List<String> _ids(String? s) =>
      [for (final x in (s ?? '').split(',')) if (x.trim().isNotEmpty) x.trim()];

  static String _random() {
    final r = Random.secure();
    return base64UrlEncode(List.generate(48, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// Opens the browser and waits for Google to return to this computer.
  Future<String?> _desktop(Map<String, String> extra) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final redirect = 'http://127.0.0.1:${server.port}';
      final verifier = _random(), state = _random();
      final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': _clientId, 'redirect_uri': redirect, 'response_type': 'code',
        'scope': driveScope, 'access_type': 'offline', 'prompt': 'consent', 'state': state,
        'code_challenge': base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', ''),
        'code_challenge_method': 'S256', ...extra,
      });
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw const FormatException('The browser could not be opened.');
      }
      final q = await () async {
        await for (final r in server) {
          final q = r.uri.queryParameters;
          final ok = (q.containsKey('code') || q.containsKey('error')) &&
              // The file chooser may not send the state back. The code is still
              // useless to anyone else because of the PKCE verifier.
              (q['state'] == state || (extra.isNotEmpty && q['state'] == null));
          r.response
            ..statusCode = ok ? 200 : 404
            ..headers.contentType = ContentType.html
            ..write(ok ? '<title>Viruvi</title><p style="font-family:sans-serif">You can close this page and return to Viruvi.</p>' : '');
          await r.response.close();
          if (ok) return q;
        }
        throw const FormatException('Google sign-in was cancelled.');
      }()
          .timeout(const Duration(minutes: 5), onTimeout: () => throw const FormatException('Google sign-in took too long. Try again.'));
      if (q['code'] == null) throw const FormatException('Google sign-in was cancelled.');
      final r = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
        'client_id': _clientId, 'client_secret': _clientSecret, 'code': q['code']!,
        'code_verifier': verifier, 'grant_type': 'authorization_code', 'redirect_uri': redirect,
      }).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) {
        throw FormatException('Google did not accept the sign-in: ${jsonDecode(r.body)['error_description'] ?? r.statusCode}');
      }
      final j = jsonDecode(r.body);
      if (!'${j['scope']}'.contains(driveScope)) {
        throw const FormatException('Viruvi needs the Google Drive permission. Sign in again and tick its box.');
      }
      if (j['refresh_token'] != null) await save(j['refresh_token']);
      _keep(j['access_token'], j['expires_in'] - 300);
      return q['picked_file_ids'];
    } finally {
      await server.close(force: true);
    }
  }

  @override
  Future<void> signOut() async {
    if (Platform.isAndroid && _token != null) await _channel.invokeMethod('clearToken', _token);
    if (Platform.isAndroid) await _channel.invokeMethod('forget');
    _token = null;
    await save(null);
  }
}

// ---- Wi-Fi -----------------------------------------------------------------

/// Runs on the PC. Every request and reply body is encrypted by [handle].
class LanServer {
  final Future<Uint8List> Function(Uint8List) handle;
  final LanHello hello;
  LanServer(this.hello, this.handle);
  HttpServer? _server;
  int _bad = 0;

  /// Returns the addresses a phone can type in.
  Future<List<String>> start({int port = 8787}) async {
    HttpServer s;
    try {
      s = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } on SocketException {
      s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = s;
    s.listen((r) async {
      try {
        if (r.method == 'GET' && r.uri.path == '/viruvi') {
          r.response.write(jsonEncode(hello()));
        } else if (r.method == 'POST' && r.uri.path == '/viruvi' && _bad < 30) {
          final b = BytesBuilder(copy: false);
          await for (final c in r) {
            b.add(c);
            if (b.length > 150 << 20) throw const FormatException('Too large');
          }
          r.response.add(await handle(b.takeBytes()));
        } else {
          r.response.statusCode = 404;
        }
      } catch (_) {
        _bad++; // wrong pairing code; hosting must be restarted after 30
        r.response.statusCode = 403;
      }
      await r.response.close().catchError((_) => null);
    }, onError: (_) {});
    return [
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in i.addresses)
          if (!a.isLoopback && !a.isLinkLocal) '${a.address}:${s.port}'
    ];
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _bad = 0;
  }
}
