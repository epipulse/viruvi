import 'dart:typed_data';
import 'google_auth.dart';
import 'lan_api.dart';

/// The browser demo has no Google, Wi-Fi or stored secrets.
Future<String> seal(String s) async => s;
Future<String> unseal(String s) async => s;
Future<void> openPdf(String path) async {}
bool get canHostWifi => false;

class PlatformGoogleAuth implements GoogleAuth {
  PlatformGoogleAuth(Future<String?> Function() load, Future<void> Function(String?) save);
  @override
  bool get available => false;
  @override
  Future<String> token({bool interactive = false, bool fresh = false}) => throw NeedsSignIn();
  @override
  Future<List<String>> pick({String mime = '', String fileId = ''}) => throw NeedsSignIn();
  @override
  Future<void> signOut() async {}
}

class LanServer {
  final Future<Uint8List> Function(Uint8List) handle;
  final LanHello hello;
  LanServer(this.hello, this.handle);
  Future<List<String>> start({int port = 8787}) => throw UnsupportedError('Not available in the demo.');
  Future<void> stop() async {}
}
