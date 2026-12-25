# Sticky Notes MCP: a sticky note for macOS that shows what Claude Code and Codex are waiting on

[![Tests](https://github.com/Razepriv/Sticky-Notes-MCP/actions/workflows/tests.yml/badge.svg)](https://github.com/Razepriv/Sticky-Notes-MCP/actions/workflows/tests.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 26 or later](https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey.svg)

**Your AI agents work fast, until they need you. Sticky Notes MCP makes sure you notice.**

<p align="center">
  <img src="docs/images/clearing.gif" width="720" alt="An item from Claude lands on the note. It is ticked off, and a plush cat with glasses gets up, crosses it out, tears it off and throws it away.">
</p>

Picture Maya, who builds websites for three clients. Claude Code is writing a proposal, Codex is fixing a login, and Maya is on the phone. Forty minutes later it turns out that Claude had one question, and stopped after two minutes to ask it.

With Sticky Notes MCP, the question is on a sticky note on the screen: **Send the proposal? For Dana. Website.** One tick says yes and, if Maya has turned that on, tells Claude to go ahead. The cat gets up, crosses it out, tears it off and throws it away. Maya never had to go looking.

**Sticky Notes MCP is a free, open-source sticky note app for macOS that shows everything Claude Code and Codex are waiting on you for:** questions, permission requests, finished work to review, and to-dos. The agents write it themselves, through an [MCP](https://modelcontextprotocol.io) server and hooks. Everything stays on your Mac.

**[Try a note in your browser](https://razepriv.github.io/Sticky-Notes-MCP/)**, then [install the app](#install).

<p align="center">
  <img src="docs/images/napping.png" width="300" alt="Sticky Notes MCP on yellow ruled paper: a plush cat lies on the top edge of the note">
  <img src="docs/images/note.png" width="300" alt="Sticky Notes MCP on white ruled paper with a blue pin, a white bunny on its edge, and one item crossed out">
</p>

## Contents

[Features](#features) · [Install](#install) · [Connect your agents](#connect-claude-code-or-codex) · [How it works](#how-it-works) · [MCP tools](#mcp-tools) · [REST API](#rest-api) · [Privacy](#privacy-and-security) · [FAQ](#faq) · [Contributing](#contributing)

## Features

- **Shows what needs you.** Permission requests, questions, finished work to review, and to-dos, in that order. A request says what the agent wants to do, such as *Run “npm test”?*, and its details have the whole command.
- **Says for what and for whom.** Each row names the project, the chat, and the client or person if the agent knows it. Work in a subfolder or a Git worktree counts for its project.
- **Takes you there.** A click opens the exact Codex chat, or the Claude app with the chat's name on the note.
- **Approve with one tick.** You have five seconds to undo. If you want, approving a question also tells the agent to go ahead.
- **Paper that behaves like paper.** The note hangs from a pin. A new item drops onto it and makes it swing. A longer list is heavier, so it swings slower. Pull the corner to turn the page, and let go too early and it falls back. It is drawn with Metal, and nothing is drawn while nothing moves.
- **A creature of your own.** A soft cat, bunny, bear, frog or dragon that naps on the note, looks up when something is new, and likes to be petted. Pick its fur color, its name, and glasses, a bow tie, a scarf or a party hat. Or choose nobody.
- **As serious as you like.** Five ready-made styles, from classic yellow to slate, with handwriting or clean letters. Or choose the paper, lines, pin, pen, sounds and volume yourself.
- **Stays out of your way.** The note lives on the desktop, behind your windows. Click it, or its icon in the menu bar, and it comes to the front. It goes back when you are done. Or keep it always on top, or only in the menu bar.
- **One star a day** for clearing the note. No points and no streaks.

<p align="center"><img src="docs/images/creatures.png" width="720" alt="The five plush creatures lying on the note: cat, bunny, bear, frog and dragon"></p>

## Install

There is no ready-made download yet, so you build it yourself. You need macOS 26 or later and Xcode with Swift 6.2 or later.

```bash
git clone https://github.com/Razepriv/Sticky-Notes-MCP.git
cd Sticky-Notes-MCP
./scripts/build-app.sh --install
```

This builds `StickyNotesMCP.app` and puts it in your Applications folder. Open it from there. The first time, it sets itself to start when you log in. You can turn that off in its settings.

To change the paper, the creature, the sounds or where the note lives, click the gear on the note. Opening the app again from Applications or Spotlight also brings up the note and its settings.

## Connect Claude Code or Codex

The first time you open the app from Applications, it finds the agents on your Mac and offers one button that connects them. The window lists every change first, and your settings files are copied before anything changes. In Codex, review the new hooks with `/hooks` afterwards.

To do it later, right-click the note, choose **Connect agents…** and press **Connect** beside Claude or Codex. **Disconnect** in the same window takes out everything Sticky Notes MCP added.

<details>
<summary>What connecting changes</summary>

| | Claude Code | Codex |
|---|---|---|
| MCP server | `claude mcp add --scope user sticky-notes -- <helper> mcp claude` | `codex mcp add sticky-notes -- <helper> mcp codex` |
| Hooks | `~/.claude/settings.json` | `~/.codex/hooks.json` |
| Runs its own two tools without asking | A rule for `mcp__sticky-notes__*` | A setting in `~/.codex/config.toml` |

`<helper>` is `/Applications/StickyNotesMCP.app/Contents/Helpers/sticky-notes`.
</details>

## How it works

```
Claude Code ─┬─ MCP tool call ──▶ sticky-notes mcp ──┐
             └─ hook event ─────▶ sticky-notes hook ─┤
                                                  ├─▶ SQLite ◀──▶ StickyNotesMCP.app
Codex ───────┬─ MCP tool call ──▶ sticky-notes mcp ──┤                  ▲
             └─ hook event ─────▶ sticky-notes hook ─┘                  │
Your scripts ── REST API on 127.0.0.1 ────────────────────────────────┘
```

- **The MCP server** is a small helper that the agent starts and talks to over standard input and output. The agent uses it to add items on purpose.
- **The hooks** report what an agent does not think to report: that it waits for permission, that it has finished, or that you have answered.
- **The database** is one file on your Mac. Items are saved even while the note is closed, and the note reads it once a second.

## MCP tools

| Tool | What it does | Required | Optional |
|---|---|---|---|
| `add_item` | Puts a question, a review or a to-do on the note | `kind`, `title`, `folder` | `for`, `question`, `details`, `prompt`, `link` |
| `list_items` | Lists a folder's items and whether you approved them | `folder` | `state` |

`question` is required when `kind` is `question`.

## REST API

The API is off until you turn on **Settings… → REST API → Let my scripts use the note**. It runs while the app is open, at `http://127.0.0.1:47823/v1`. Copy the token from the same place.

```bash
curl -X POST http://127.0.0.1:47823/v1/items \
  -H "Authorization: Bearer $STICKY_NOTES_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"kind": "todo", "title": "Renew the domain", "agent": "claude", "folder": "/Users/me/site", "for": "Dana at Acme"}'
```

| Request | What it does |
|---|---|
| `GET /v1/health` | Says that the API is running. Needs no token. |
| `GET /v1/items` | What is on the note now. Add `?state=approved`, `cleared`, `open` or `continuing` for other items. |
| `POST /v1/items` | Adds an item |
| `GET /v1/items/{id}` | One item |
| `DELETE /v1/items/{id}` | Closes an item |

Only programs on your Mac can connect, and web pages are refused. The API cannot approve items, because approving can tell an agent to go ahead. The full description is in [docs/openapi.yaml](docs/openapi.yaml).

## Privacy and security

- Sticky Notes MCP has no account, no server and no tracking, and it contacts nothing on the internet. If you let it continue an agent, that agent uses its own connection.
- Items are stored unencrypted in `~/Library/Application Support/StickyNotesMCP`, readable only by your user account. That includes the commands agents ask to run and their last messages. Plain passwords and keys in commands are hidden, as far as the app can recognize them.
- Text from agents is shown as plain text and never run.
- It never skips an agent's permission checks.

To report a security problem, see [SECURITY.md](SECURITY.md).

## FAQ

### What is Sticky Notes MCP?

Sticky Notes MCP is a sticky note app for macOS that shows what Claude Code and Codex are waiting on you for. Agents add items through MCP and hooks, and you answer, review or approve them.

### How do I know when Claude Code is waiting for my input?

Connect Claude Code to Sticky Notes MCP. Its questions, permission requests and finished work then appear on a note on your desktop, with a sound if you want one. The number in the menu bar tells you how many are waiting. If you like, the note can stay on top of your other windows.

### Does it work with Codex?

Yes. Codex connects the same way, and clicking an item opens the exact chat.

### Does it work with Cursor or other MCP clients?

Not yet. The app connects Claude Code and Codex. Your own scripts can add items through the REST API.

### Can I answer permission requests on the note?

No. The note shows them and takes you to the chat, where you answer them.

### Does it send my data anywhere?

No. Everything stays in one file on your Mac.

### Is it free?

Yes. It is open source under the MIT license.

### Is there a Windows version, or one in the App Store?

No. The app is written for macOS with AppKit, SwiftUI and Metal. [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md) says what each store would take.

## Development

```bash
swift build
swift test
./scripts/build-app.sh
```

It is one Swift package without third-party code.

| Part | What it is |
|---|---|
| `Sources/TodoCore` | Items, the database, all rules, and the REST API without its network part |
| `Sources/sticky-notes` | The helper: MCP server and hooks |
| `Sources/StickyNotesMCP` | The app |

Set `STICKY_NOTES_HOME` to a folder to try the app with a separate note. The design is described in [docs/superpowers/specs](docs/superpowers/specs/2026-12-23-todo-note-design.md).

## Contributing

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first, and the [code of conduct](CODE_OF_CONDUCT.md).

## License

[MIT](LICENSE) © 2026 Razeen Shaheed

Sticky Notes MCP is an independent project. It is not made or endorsed by Anthropic, OpenAI or Apple. Claude, Codex, macOS and other names belong to their owners.
