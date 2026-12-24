# Publishing Todo Note as an app

Checked on 2026-12-25.

| Way | Possible now? | What is missing |
|---|---|---|
| Build from source | Yes | Nothing |
| Download from GitHub | Soon | A Developer ID certificate and Apple's notarization |
| Mac App Store | Not in this form | A version that works inside Apple's sandbox |
| Microsoft Store | No | A Windows version |

## Download from GitHub

This fits the app best, because nothing about it has to change. macOS warns about downloaded apps that Apple has not checked. To avoid that warning:

1. Join the [Apple Developer Program](https://developer.apple.com/programs/), $99 a year.
2. Create a **Developer ID Application** certificate. The certificates for the App Store, called Apple Distribution, are not for this.
3. Give the app an identifier of your own instead of `local.todo-note`, and an icon.
4. Sign the app and its helper with the hardened runtime, have Apple notarize them, and attach the result to a GitHub release.

## Mac App Store

Apple's [review guidelines, 2.4.5](https://developer.apple.com/app-store/review/guidelines/) ask Mac apps to be sandboxed and self-contained, and not to start at login without consent. Todo Note does three things that go against this:

- It edits the settings of Claude Code and Codex, which are outside its own folder.
- It starts the `claude` and `codex` commands, and the agents start its helper.
- It turns on start at login by itself the first time.

A store version would be a smaller app: the note and the REST API, with the agents connected by a separate download or by hand. It has to ask before it starts at login. Whether Apple accepts that is not certain.

## Microsoft Store

The store takes [MSIX packages, MSI or EXE installers, and web apps](https://learn.microsoft.com/en-us/windows/apps/publish/). [Registration is free](https://learn.microsoft.com/en-us/windows/apps/publish/partner-center/open-a-developer-account) in Microsoft's new sign-up, with an identity check.

The app itself cannot run on Windows, because its window, drawing and sounds use Apple's frameworks. A Windows version is a new app. The rules for items, the MCP messages and the REST API can serve as its description.
