# Contributing to Sticky Notes MCP

Thank you for helping. Small, focused changes are the easiest to review.

## Before you start

- **Bug:** open an issue with what you did, what you expected and what happened.
- **Idea:** open an issue before you write much code, so that nobody works for nothing.
- **Security problem:** do not open an issue. See [SECURITY.md](SECURITY.md).

## Setting up

You need macOS 26 or later and Xcode with Swift 6.2 or later.

```bash
swift build
swift test
```

To try the app without touching your own note:

```bash
STICKY_NOTES_HOME="$(mktemp -d)" swift run StickyNotesMCP
```

## Rules for the code

These keep the app safe for the people who use it:

- No third-party packages.
- Nothing contacts the internet. The REST API listens on `127.0.0.1` only.
- Text from agents and from the API is untrusted. Show it with `Text(verbatim:)`, never as a format string or Markdown.
- Start programs with separate arguments, never through a shell string.
- Never pass a flag that skips an agent's permission checks, and never let a program approve an item.
- Tests use temporary folders and stand-in commands. They never touch a real note, real agent settings or a real agent.
- Everything that moves has a quiet version for Reduce Motion.

## Pull requests

1. Make a branch from `main`.
2. Add a test for what you change.
3. Run `swift test`.
4. Say in the pull request what changes for the user. Add a picture if it can be seen.

By contributing, you agree that your work is licensed under the [MIT license](LICENSE).
