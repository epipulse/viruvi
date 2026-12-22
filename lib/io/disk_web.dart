import 'dart:typed_data';
import 'disk_api.dart';

/// The browser demo keeps nothing after the page is closed.
const bool isDemo = true;

class Disk implements DiskApi {
  final _files = <String, String>{};
  final _pdf = <String, Uint8List>{};
  Map<String, dynamic> _settings = {};
  @override
  Future<List<String>> list() async => _files.keys.toList();
  @override
  Future<String> read(String id) async => _files[id] ?? '';
  @override
  Future<void> append(String id, String text) async =>
      _files[id] = (_files[id] ?? '') + text;
  @override
  Future<void> delete(String id) async => _files.remove(id);
  @override
  Future<Map<String, dynamic>> settings() async => _settings;
  @override
  Future<void> saveSettings(Map<String, dynamic> s) async => _settings = s;
  @override
  Future<void> savePdf(String review, String rid, Uint8List b) async =>
      _pdf['$review/$rid'] = b;
  @override
  Future<Uint8List?> readPdf(String review, String rid) async =>
      _pdf['$review/$rid'];
  @override
  Future<String?> pdfPath(String review, String rid) async => null;
}
