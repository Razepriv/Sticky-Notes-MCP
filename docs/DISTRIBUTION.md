# Publishing Sticky Notes MCP as an app

Checked on 2026-12-25.

| Way | Possible now? | What is missing |
|---|---|---|
| Build from source | Yes | Nothing |
| Download from GitHub | Almost | Your Developer ID certificate and a saved password for Apple's notarization |
| Mac App Store | Not in this form | A version that works inside Apple's sandbox |
| Microsoft Store | No | A Windows version |

## Download from GitHub

This fits the app best, because nothing about it has to change. macOS warns about downloaded apps that Apple has not checked, so the app has to be signed with a Developer ID and notarized.

The icon, the identifier `io.github.razepriv.sticky-notes` and the script that does the signing are ready. What is left needs your Apple account.

### Once

1. **Choose the account.** It has to be in the [Apple Developer Program](https://developer.apple.com/programs/), $99 a year. The name on it, yours or a company's, is the name in the signature that everybody can read. Keep to one account, because later versions should have the same signature.
2. **Make a Developer ID Application certificate.** Only the Account Holder can [do this](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/), under Certificates, Identifiers & Profiles. Choose Developer ID, then Developer ID Application. Apple Development and Apple Distribution certificates do not work for this. Install the certificate on the Mac that has its private key, and check that it is listed:

   ```bash
   security find-identity -v -p codesigning
   ```

3. **Make an app-specific password** at [account.apple.com](https://account.apple.com), under Sign-In and Security. Apple describes it [here](https://support.apple.com/en-us/102654).
4. **Save it in the keychain** under a name, here `sticky-notes`. The command asks for your Apple ID, the app-specific password and the Team ID, which is the code in brackets in the certificate's name:

   ```bash
   xcrun notarytool store-credentials sticky-notes
   ```

### For every version

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `scripts/build-app.sh`, and commit.
2. Build, sign, notarize and zip:

   ```bash
   scripts/release.sh --identity "Developer ID Application: Name (TEAMID)" --profile sticky-notes
   ```

   It sends the app to Apple, waits for the answer, and makes `.build/StickyNotesMCP-<version>.zip` with its SHA-256 beside it. It stops with a message if anything is missing or refused. It does not publish anything.
3. Try the zip on another Mac or another user account: download it with a browser, unzip it, move the app to Applications and open it.
4. Make a GitHub release and attach the zip and the `.sha256` file.

### Good to know

- **Apple silicon only.** The script builds for the kind of Mac it runs on. On an Apple silicon Mac the download does not start on an Intel Mac.
- **No entitlements.** The hardened runtime blocks some things unless the app asks for them. Tried on 2026-12-25 with an ad-hoc signature: editing the agents' settings with JavaScriptCore, compiling the Metal shaders and starting other programs all work without any. JavaScriptCore then runs without its fast compiler, which these small files do not need.
- **The icon** is drawn by `scripts/make-icon.swift`. Run `swift scripts/make-icon.swift Resources/AppIcon.icns` after changing it.

## Mac App Store

Apple's [review guidelines, 2.4.5](https://developer.apple.com/app-store/review/guidelines/) ask Mac apps to be sandboxed and self-contained, and not to start at login without consent. Sticky Notes MCP does three things that go against this:

- It edits the settings of Claude Code and Codex, which are outside its own folder.
- It starts the `claude` and `codex` commands, and the agents start its helper.
- It turns on start at login by itself the first time.

A store version would be a smaller app: the note and the REST API, with the agents connected by a separate download or by hand. It has to ask before it starts at login. Whether Apple accepts that is not certain.

The text and pictures for its page in the store are ready in [store/listing.md](store/listing.md).

## Microsoft Store

The store takes [MSIX packages, MSI or EXE installers, and web apps](https://learn.microsoft.com/en-us/windows/apps/publish/). [Registration is free](https://learn.microsoft.com/en-us/windows/apps/publish/partner-center/open-a-developer-account) in Microsoft's new sign-up, with an identity check.

The app itself cannot run on Windows, because its window, drawing and sounds use Apple's frameworks. A Windows version is a new app. The rules for items, the MCP messages and the REST API can serve as its description.
