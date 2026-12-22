# Firebase setup

Project: `viruvi-ee697`, on the free Spark plan. Do not upgrade to Blaze: Viruvi does not use Cloud Storage.

Done:

- Google sign-in is on, with the public name "Viruvi"
- Android app `org.epinava.viruvi` is registered, with the release signing fingerprint
- Google Drive, Google Sheets and Google Picker APIs are on
- Permissions: `openid`, `userinfo.email`, `userinfo.profile` and `drive.file` (all non-sensitive)
- Audience is External and the publishing status is "In production"
- Desktop OAuth client "Viruvi Windows" exists

Still to do:

1. Add the secrets below in GitHub, under **Settings > Secrets and variables > Actions**.
2. Connect the app to Google sign-in and Drive (not built yet).
3. Test sharing with two Gmail accounts.

| Secret | Used for |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android signing key |
| `ANDROID_KEYSTORE_PASSWORD` | Android signing key password |
| `ANDROID_KEY_ALIAS` | Android signing key name |
| `GOOGLE_DESKTOP_CLIENT_SECRET` | Windows sign-in (the build does not use it yet) |

Do not put the desktop client secret, the Android signing key or any password in this public repository.
