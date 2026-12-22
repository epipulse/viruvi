# Firebase setup

Project: `viruvi-ee697`, on the free Spark plan. Do not upgrade to Blaze: Viruvi does not use Cloud Storage.

Done:

- Google sign-in is on, with the public name "Viruvi"
- Android app `org.epinava.viruvi` is registered, with the release signing fingerprint

Still to do:

1. Accept the Google Cloud Terms of Service (account owner only).
2. Enable the Google Drive, Google Sheets and Google Picker APIs.
3. In **Google Auth Platform > Data access**, add only the scope `.../auth/drive.file`.
4. In **Clients**, create an OAuth client of type **Desktop app**.
5. Connect the app to sign-in, then test sharing with two Gmail accounts.

Do not put the desktop client secret, the Android signing key or any password in this public repository.
