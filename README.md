<img src="assets/logo.svg" width="88" alt="">

# Viruvi

Systematic Review Manager for Windows and Android, with every feature on both and swipe screening on touch, published by [Epinava](https://epinava.org).

Viruvi takes a review team from search results to a PRISMA 2020 flow diagram. There is no Viruvi server: reviews are stored on each author's device and shared as files.

## What works now

| Step | Details |
|---|---|
| Import | RIS, PubMed NBIB, BibTeX, CSV, EndNote XML; source, date and full search text for each file |
| Duplicates | DOI, PMID and title matching; side-by-side check; undo |
| Authors and assignment | Roles, teams, random sharing, workload shares, team pairing, open pool |
| Screening | Title and abstract, then full text; keyboard and swipe; labels, notes, highlights |
| Conflicts and agreement | Chosen resolvers, percent agreement, Cohen's kappa, batch sign-off |
| Output | PRISMA 2020 flow diagram (SVG), all decisions (CSV), included studies (RIS) |

Not built yet: Google sign-in, Drive and Sheets sync, AI, protocol and search tools, data extraction, risk of bias, meta-analysis.

**Known limits:** until Google sign-in is added, authors choose their own name from a list, so identity is not checked. Votes are hidden inside the app, but a share file is not encrypted.

## Release a version

1. Add the Android signing key once: **Settings > Secrets and variables > Actions**, with `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_ALIAS`. Keep your own backup of the key. Without it you cannot update the app on people's phones.
2. Push a tag such as `v0.1.0`. GitHub builds the Windows installer and Android APK and adds them to Releases.

To publish the website and demo, set **Settings > Pages > Source** to **GitHub Actions** once.

## Develop

```
flutter pub get
flutter test
flutter run -d chrome
```

Every change to a review is stored as an event, and merging two copies combines their events. See `lib/core/project.dart`.

References are listed in [references/REFERENCES.md](references/REFERENCES.md).
