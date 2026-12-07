# clipperZero for macOS

clipperZero is a small, menu bar clipboard-history app for macOS. Press **Control–Option–V** to open its window, search recent copies, and select an item. clipperZero puts the item back on the clipboard so you can paste it with **⌘V**.

## Features

- Keeps copied text, links, images, and files in a rolling 30-minute history while the app is running.
- Lets you save items beyond 30 minutes. Saved files are copied into clipperZero's storage, so they remain available if the original is moved or deleted.
- Stores saved login records in the macOS Keychain. Unlock Logins with Touch ID or your Mac password, search by nickname, and copy an ID or password.
- Offers browser AutoFill in Safari and Google Chrome when the saved HTTPS website matches the open page. It fills the form and leaves submission to you.
- Clears a copied password after 30 seconds if it is still on the clipboard.

## Sharing pilot

Use the **Sharing** tab to send an individual file or photo up to **25 MB**. Sign in with Google to create personal links or share to a Team library. Guest links last **1 or 7 days** and can require the invited Google email address. Uploaded copies expire after seven days by default. Choose **Keep permanently** to retain a copy until it is removed.

Each individual or team can connect their own Supabase project. The project owner deploys the backend and receiver page once. Teammates use that project's public settings and sign in with their own Google accounts. Recipients open links in a browser on Mac, iPhone, Android, or Windows.

[Set up Sharing and run the pilot checks](docs/SHARING.md)

## Build and run

Requirements are a Mac with the Xcode Command Line Tools installed. The build targets the macOS SDK available on the build machine.

From Terminal, in this repository directory, run:

```sh
./build.sh
open build/clipperZero.app
```

The build creates and ad-hoc signs `build/clipperZero.app`. This is a local development build and is not notarized for distribution. macOS may show a security warning when opening it. The app puts a clipboard icon in the menu bar. Press **⌘Q** while clipperZero is active or choose **Quit clipperZero** from the menu bar icon. Use **⌘V** to paste into setup fields.

## Browser AutoFill setup

AutoFill uses macOS Automation to ask Safari or Chrome to fill the active page. Approve clipperZero's browser-control prompt when macOS presents it. In Chrome, enable **View → Developer → Allow JavaScript from Apple Events**. In Safari, show the web developer features in Safari Settings, then enable **Allow JavaScript from Apple Events** in its developer menu if available. AutoFill only fills an HTTPS page on the saved website's exact origin. Review the fields before submitting the form.

## Data and privacy

Recent history stays in app memory and clears when clipperZero quits. The app checks the system pasteboard periodically while it is running. Clipboard items the source app marks as concealed, transient, or automatically generated are skipped. Plain text that looks like a credential may trigger a confirmation prompt. Dismissing that prompt skips the item unless you choose **Keep in History**.

Saved clips and file copies are stored locally under `~/Library/Application Support/ClipShelf/Saved`. Saved login records are kept in the macOS Keychain. Sharing uploads only the file or image you select to the configured Supabase project. History, saved clips, and logins are managed locally. A password copied from Logins is marked concealed, excluded from history, and cleared after 30 seconds if the clipboard still contains that password.

## Limitations

- clipperZero must be running to record new copies. It does not currently start automatically at login.
- Recent 30-minute history is memory-only, so quitting or restarting clears it.
- Login detection is heuristic. Some passwords may not be recognized, and ordinary text may prompt for confirmation.
- Browser AutoFill depends on macOS Automation permission and browser support. The password is sent to the page only after the saved website origin matches the active page.
- This project is an early local build. Touch ID and browser AutoFill should be verified on the target Mac before relying on them.

## Project layout

- `Sources/` contains the SwiftUI interface, clipboard monitor, local storage, Keychain access, and browser integration.
- `Resources/fill.js` fills a matching sign-in form in the browser.
- `Tests/` contains lightweight local checks for expiration, file snapshots, website matching, and form filling.
- `supabase/` contains the database migration and sharing function.
- `web/` contains the browser receiver and its configuration template.
- `build.sh` compiles and assembles the app bundle.

## License

No license has been selected yet. All rights remain with the copyright holder unless a license is added.
