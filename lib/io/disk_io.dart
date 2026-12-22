import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'disk_api.dart';

const bool isDemo = false;

/// One append-only file per review in the app's own folder.
class Disk implements DiskApi {
  final Directory? folder;
  Disk([this.folder]);

  Future<Directory> _dir() async {
    final base = folder ?? await getApplicationSupportDirectory();
    return Directory('${base.path}/reviews').create(recursive: true);
  }

  Future<File> _file(String id) async => File('${(await _dir()).path}/$id.srma');

  @override
  Future<List<String>> list() async => [
        await for (final f in (await _dir()).list())
          if (f is File && f.path.endsWith('.srma'))
            f.uri.pathSegments.last.replaceFirst('.srma', '')
      ];
  @override
  Future<String> read(String id) async =>
      utf8.decode(await (await _file(id)).readAsBytes(), allowMalformed: true);
  @override
  Future<void> append(String id, String text) async => (await _file(id))
      .writeAsString(text, mode: FileMode.append, flush: true);

  /// Kept as a .deleted file so an accidental delete can be recovered.
  @override
  Future<void> delete(String id) async {
    final f = await _file(id);
    await f.rename('${f.path}.deleted');
  }
}
