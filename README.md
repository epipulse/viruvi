<img src="assets/logo.svg" width="88" alt="">

# Viruvi

Systematic Review Manager for Windows and Android, with every feature on both and swipe screening on touch, published by [Epinava](https://epinava.org).

Viruvi takes a review team from the protocol to the final report. There is no Viruvi server.

## What it does

| Step | Details |
|---|---|
| Plan | Protocol sections for PROSPERO or OSF; search builder for six databases with PubMed counts |
| Import | RIS, PubMed NBIB, BibTeX, CSV, EndNote XML; start at screening, full text, extraction or meta-analysis |
| Duplicates | DOI, PMID and title matching; side-by-side check; undo |
| Team | Roles, teams, random sharing, team pairing, open pool; performance page for admins |
| Screening | Title and abstract, then full text; keyboard and swipe; labels, notes, PDFs |
| Conflicts and agreement | Chosen resolvers, Cohen's kappa, batch sign-off |
| Extraction | Editable form, double extraction, RoB 2, ROBINS-I, Newcastle-Ottawa, QUADAS-2 |
| Meta-analysis | RR, OR, RD, MD, SMD, proportions, ratios with CI; fixed, Mantel-Haenszel, DerSimonian-Laird, REML, Hartung-Knapp; subgroups; Egger; customisable plots; R script |
| Report | GRADE, PRISMA 2020 diagram and checklist, full HTML report |
| AI | Your own Gemini key or Ollama; suggestions only, never a vote |

## How decisions are shared

- **Google Sheet:** the review lives in the admin's Drive. Each change is one row in the Log tab, and each stage has a readable tab with one row per article.
- **Wi-Fi:** phones connect to the Windows app with a pairing code. Traffic is encrypted.
- **Share file:** works anywhere, but is not encrypted.

**Known limits:** votes in the Sheet are scrambled, not strongly encrypted, so a determined co-author could read them. An author with edit access could also change the Sheet by hand. Statistics are tested against R's `metafor`; repeat important results with the R script before publishing.

## Release a version

1. Add the Android signing key once: **Settings > Secrets and variables > Actions**, with `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_ALIAS`. Add `GOOGLE_DESKTOP_CLIENT_SECRET` for Google sign-in on Windows. Keep your own backup of the key. Without it you cannot update the app on people's phones.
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
