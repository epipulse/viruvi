/// Google access limited to files used with Viruvi (the drive.file scope).
abstract class GoogleAuth {
  bool get available;

  /// A current access token. With [interactive] the user may be asked to sign in.
  Future<String> token({bool interactive = false, bool fresh = false});

  /// Lets the user choose files in Drive, which gives Viruvi access to them.
  Future<List<String>> pick({String mime = '', String fileId = ''});
  Future<void> signOut();
}

class NeedsSignIn implements Exception {
  @override
  String toString() => 'Sign in to Google to continue.';
}

const driveScope = 'https://www.googleapis.com/auth/drive.file';
