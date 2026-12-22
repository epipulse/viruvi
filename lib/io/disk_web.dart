import 'disk_api.dart';

/// The browser demo keeps nothing after the page is closed.
const bool isDemo = true;

class Disk implements DiskApi {
  final _files = <String, String>{};
  @override
  Future<List<String>> list() async => _files.keys.toList();
  @override
  Future<String> read(String id) async => _files[id] ?? '';
  @override
  Future<void> append(String id, String text) async =>
      _files[id] = (_files[id] ?? '') + text;
  @override
  Future<void> delete(String id) async => _files.remove(id);
}
