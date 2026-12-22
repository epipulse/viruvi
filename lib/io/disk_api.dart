/// Where reviews are kept. One append-only text file per review.
abstract class DiskApi {
  Future<List<String>> list();
  Future<String> read(String id);
  Future<void> append(String id, String text);
  Future<void> delete(String id);
}
