import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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

  Future<File> _file(String id) async {
    if (!RegExp(r'^\w+$').hasMatch(id)) throw const FormatException('Invalid review ID.');
    return File('${(await _dir()).path}/$id.srma');
  }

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

  Future<File> _settingsFile() async =>
      File('${(await _dir()).parent.path}/settings.json');
  @override
  Future<Map<String, dynamic>> settings() async {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(await (await _settingsFile()).readAsString()));
    } catch (_) {
      return {}; // first run, or a damaged file: start with defaults
    }
  }

  @override
  Future<void> saveSettings(Map<String, dynamic> s) async {
    final f = await _settingsFile(), t = File('${f.path}.new');
    await t.writeAsString(jsonEncode(s), flush: true);
    await t.rename(f.path);
  }

  Future<File> _pdf(String review, String rid) async {
    // IDs can arrive from other people's files, so they must be plain.
    if (!RegExp(r'^\w+$').hasMatch(review) || !RegExp(r'^\w+$').hasMatch(rid)) {
      throw const FormatException('Invalid article ID.');
    }
    final d = await Directory('${(await _dir()).parent.path}/pdfs/$review')
        .create(recursive: true);
    return File('${d.path}/$rid.pdf');
  }

  @override
  Future<void> savePdf(String review, String rid, Uint8List bytes) async =>
      (await _pdf(review, rid)).writeAsBytes(bytes, flush: true);
  @override
  Future<Uint8List?> readPdf(String review, String rid) async {
    final f = await _pdf(review, rid);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<String?> pdfPath(String review, String rid) async {
    final f = await _pdf(review, rid);
    return await f.exists() ? f.path : null;
  }
}
