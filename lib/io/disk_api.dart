import 'dart:typed_data';

/// Where reviews are kept. One append-only text file per review.
abstract class DiskApi {
  Future<List<String>> list();
  Future<String> read(String id);
  Future<void> append(String id, String text);
  Future<void> delete(String id);

  /// Small settings kept on this device only, never shared.
  Future<Map<String, dynamic>> settings();
  Future<void> saveSettings(Map<String, dynamic> s);

  Future<void> savePdf(String review, String rid, Uint8List bytes);
  Future<Uint8List?> readPdf(String review, String rid);
  Future<String?> pdfPath(String review, String rid);
}
