# Firebase setup

These steps need the account owner. None of them needs a payment card.

1. Turn on [2-Step Verification](https://myaccount.google.com/signinoptions/two-step-verification) for the Google account. Firebase does not open without it.
2. Open the [Firebase console](https://console.firebase.google.com/) and create a project named `viruvi`. Google Analytics is not needed.
3. In **Authentication > Sign-in method**, turn on **Google** and choose a support email. That address is shown to users.
4. In **Project settings > Your apps**, add an **Android** app with the package name `org.epinava.viruvi`.
5. In the [Google Cloud console](https://console.cloud.google.com/), for the same project, enable the **Google Drive API** and **Google Sheets API**.
6. In **Google Auth Platform > Data access**, add only the scope `.../auth/drive.file`.
7. In **Clients**, create an OAuth client of type **Desktop app**.

Do not put the desktop client secret or any key in this public repository. Do not upgrade to the Blaze plan: Viruvi does not use Cloud Storage.
