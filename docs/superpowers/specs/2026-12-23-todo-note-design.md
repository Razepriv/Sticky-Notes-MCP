# Todo Note: version one design

Date: 2026-12-23
Status: waiting for review
Working name: **Todo Note** (app), `todo-note` (helper)

## Summary

Todo Note is a yellow sticky note for the Mac that shows what your coding agents are waiting on you for. Claude Code and Codex add items to it automatically. You click an item to open the chat it came from, check the work, and approve it.

It is for one person on one Mac. It has no accounts, no server, and no installer.

### What success looks like

- When an agent finishes real work, asks a question, or needs permission, it appears on the note without you asking.
- One click gets you to the right place to check it.
- The note never shows more than six items unless you expand it, and items you have already dealt with disappear on their own.

### Decisions already made

| Topic | Decision |
|---|---|
| How items arrive | Automatically |
| Audience | Personal use, Mac only |
| Claude Code click | Opens the Claude app and shows the session name; the dialog also offers "Open in terminal" |
| Codex click | Opens the exact chat |
| Approve | Closes the item; an optional toggle also tells the agent to continue |
| Position | Your choice of three modes |
| Look | Classic Mac Stickies |
| Running prompts | Version two |

## Architecture

There are three units in one Swift package, with no third-party code.

| Unit | What it does | Depends on |
|---|---|---|
| `TodoCore` (library) | Item model, database, and every rule about adding, merging, clearing, and ordering items | SQLite (built into macOS) |
| `todo-note` (command-line helper) | Receives items from agents, in two modes: `mcp` and `hook` | `TodoCore` |
| `TodoNote.app` (the note) | Draws the note, opens chats, approves, continues agents, connects agents | `TodoCore` |

```
Claude Code ─┬─ MCP tool call ──▶ todo-note mcp ──┐
             └─ hook event ─────▶ todo-note hook ─┤
                                                  ├─▶ SQLite ◀──▶ TodoNote.app
Codex ───────┬─ MCP tool call ──▶ todo-note mcp ──┤
             └─ hook event ─────▶ todo-note hook ─┘
```

The helper and the app never talk to each other directly. They share the database, so items are saved even when the note is closed.

The helper ships inside the app at `TodoNote.app/Contents/Helpers/todo-note`. The app is built on this Mac, copied to `/Applications`, and targets macOS 26 or later.

### Approaches considered

- **The app hosts the MCP server.** One part fewer, but agents could not add items while the note is closed.
- **Electron.** Easier to bring to Windows later, but heavy for a small note. Windows is not a goal for this version. `TodoCore` keeps its rules separate from the interface.

## Data

Database: `~/Library/Application Support/TodoNote/items.sqlite`, in WAL mode so several helpers can write at once. The app checks for changes once a second using `PRAGMA data_version`.

### Items

| Field | Notes |
|---|---|
| `id` | UUID |
| `kind` | `permission`, `question`, `review`, or `todo` |
| `agent` | `claude` or `codex` |
| `chat_id` | Empty until the chat is known |
| `folder` | Shown in the dialog |
| `title` | Up to 80 characters |
| `question` | Up to 300 characters |
| `details` | Up to 4,000 characters |
| `prompt` | Up to 8,000 characters |
| `link` | A file path or an `https` address |
| `source` | `tool` or `hook` |
| `marker` | A short status such as "Couldn't continue" |
| `state` | `open`, `continuing`, `approved`, or `cleared` |
| `created_at`, `updated_at`, `closed_at` | |

Text over the limit is shortened with an ellipsis and never rejected. Closed items are deleted after 30 days.

### Chats

One row per agent and chat ID: `chat_name` (shown on the note and in the dialog), `folder`, `turn_started_at`, and `last_event_at`.

### Rules

1. **One status item per chat.** `question` and `review` share one slot per chat, and a newer one replaces the older one. A `permission` item has its own slot. While it is showing, it covers the chat's other status item, which comes back once the request is answered.
2. **To-dos are separate.** A chat can have several. Adding one with the same title updates the existing one.
3. **Order.** `permission`, then `question`, `review`, and `todo`. Oldest first within each group.
4. **Six visible.** The rest sit behind "+N more," which expands the note.

## How items arrive

### MCP tools

The helper offers two tools.

**`add_item`** takes `kind` (`question`, `review`, or `todo`), `title`, `folder` (the agent's working folder), and optional `question`, `details`, `prompt`, and `link`. `question` is required when `kind` is `question`. It returns the item's ID. The agent supplies `folder` because the helper cannot rely on its own working directory; the hook's `cwd` replaces it once the item is matched to a chat.

**`list_items`** takes `folder` and an optional `state`. It returns the ID, kind, title, and state of that folder's items. An agent uses it to see what you approved.

The server's instructions tell agents to add an item when they finish work that needs checking, are blocked on an answer, or find a follow-up task for the user. They also say not to add items for quick replies. The first 512 characters must make sense alone, because [Codex recommends it](https://learn.chatgpt.com/docs/extend/mcp.md).

### Hooks

Both [Claude Code](https://code.claude.com/docs/en/hooks.md) and [Codex](https://learn.chatgpt.com/docs/hooks) support these events. Each runs `todo-note hook <agent>` with the event as JSON on standard input.

| Event | What the helper does |
|---|---|
| `UserPromptSubmit` | Clears the chat's status item, because you are back in that chat. Records when the turn started. |
| `PermissionRequest` | Adds a `permission` item naming the tool. |
| `PostToolUse`, any tool | Clears the chat's `permission` item. |
| `PostToolUse`, `add_item` only | Also attaches the chat ID to the new item (see below). |
| `Stop` | Clears any `permission` item. If the turn took 2 minutes or more and the chat has no open `question` or `review`, adds a `review` item titled with the first line of its last message. |

Permission items appear only after 10 seconds, so ones you answer immediately never flash up.

To-dos are never cleared by hooks. Only you close them.

Hooks ignore a chat whose item is `continuing`. The app started that run and records its result itself.

Hooks must never get in an agent's way. The helper always exits with success, prints nothing, stops after 2 seconds, and writes problems to `~/Library/Logs/TodoNote/helper.log`. The log holds event names and errors, not message text.

### Matching an item to its chat

An MCP server is not reliably told which chat called it. Codex does not document any identifier, and Claude Code's `CLAUDE_CODE_SESSION_ID` can be out of date after `/clear`. Hooks do receive the chat's `session_id`, so the hook is the source of truth for both agents.

1. `add_item` saves the item and returns its ID.
2. The `PostToolUse` hook for that call receives both the `session_id` and the returned item ID, and attaches one to the other. Rule 1 is applied at this point.
3. **If that hook does not arrive,** the chat's next `Stop` event claims unattached items from the same agent and folder. It does this only if exactly one chat was active in that folder.
4. **If the chat is still unknown,** the item stays on the note and clicking it opens the agent's app without a specific chat.

### Chat names

- **Claude Code:** the latest `customTitle` in the session's transcript file. This format is not documented, so it may change.
- **Fallback, and Codex:** the folder name plus the first 40 characters of the latest prompt.

## The note

### Look

Based on the approved sketch: body `#FEF49C`, top bar `#F7E15A`, border `#C9B53A`, text `#412402`, Geneva 13 with the system font as fallback. It is 240 points wide and grows with its content. It looks the same in light and dark mode.

Each row has an approve box (except `permission` items, see Approve), the title, and a smaller line with the agent, the chat name, and the status ("needs your yes," "needs permission," "ready to review," or "to do"). An arrow appears when there is more to show. An empty note says "Nothing waiting."

### Actions

| Action | Result |
|---|---|
| Click a Codex item | Opens `codex://threads/<chat_id>` |
| Click a Claude item | Brings the Claude app to the front; the session name is on the row |
| Click a to-do | Opens the mini dialog |
| Click the arrow | Opens the mini dialog |
| Click the approve box | Approves the item |
| Double-click the top bar | Rolls the note up to a strip reading "3 waiting" |
| Drag the top bar | Moves the note; its position is remembered |
| Right-click | Opens the menu |

### Mini dialog

It shows the title, question, details, chat name, and folder. Depending on the item, it has these buttons:

- **Open chat**
- **Open in terminal** (Claude only): runs `claude --resume <chat_id>` in the item's folder
- **Copy prompt**, below the full prompt
- **Show file** or **Open link**: files are revealed in Finder, not opened, and links show their full address first
- **Approve** (not on `permission` items)

### Menu

- **Where it lives:** Always on top (default), On the desktop, or Menu bar only
- **Continue after approve:** off by default
- **Connect agents…**
- **Open at login:** off by default
- **Quit**

The app has no Dock icon. In "Menu bar only," the note opens from a menu bar icon that shows the count. Rolling up applies to the other two modes.

## Approve

`permission` items have no approve box, because a permission pop-up can only be answered in the agent's own app. Clicking one opens the chat, and the item clears when the agent moves on. The rest of this section covers the other three kinds.

### Toggle off

The row is crossed off, with **Undo** for 5 seconds, then disappears. The item is saved as `approved`.

### Toggle on

For `question` items with a known chat, the app also continues the agent once the 5 seconds have passed. The row shows the agent's actual question, so you can see what you are approving. The item becomes `continuing` and shows "Working…"

- Claude: `claude -p --resume <chat_id> "<message>"`
- Codex: `codex exec resume <chat_id> "<message>"`
- Message: `Approved by the user. Go ahead with: "<question>"`

| Outcome | Result |
|---|---|
| Succeeds | Becomes a `review` item with the agent's reply as its details |
| Fails, or runs over 30 minutes | Is stopped, returns as the original question marked "Couldn't continue," and the chat opens |
| App quits during the 5 seconds | Returns as `open`; nothing is sent |
| App quits while it is running | The agent is stopped. The item returns as `open`, marked "Couldn't confirm it finished." After a crash, the same happens at the next launch. |

The agent runs with your normal permission settings. The app never passes a flag that skips permissions.

For `review` and `todo` items, and questions with no known chat, Approve works the same whether the toggle is on or off.

## Connecting agents

**Connect agents…** has a Connect and a Disconnect button for each agent.

1. The app finds `claude` and `codex` using your login shell and remembers their locations and `PATH`.
2. It shows the exact changes it will make and waits for you to confirm.
3. It copies each file it will edit to `<file>.bak-<timestamp>`.
4. It adds the MCP server with the agent's own command: `claude mcp add --scope user` or `codex mcp add`.
5. It adds its hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`, leaving everything else in place.
6. It lets the agent use Todo Note's own two tools without asking each time. Otherwise every new item would trigger a permission pop-up. No other permission changes.

If a settings file cannot be read as valid JSON, the app changes nothing and says so. Disconnect removes only Todo Note's own entries. Codex asks you to review new hooks with `/hooks`, so the app reminds you to do that.

## Privacy and safety

- The app and helper make no network requests. Continuing an agent uses that agent's own connection.
- Titles, questions, details, and prompts are stored unencrypted on this Mac. File permissions (`0600`) limit them to your user account.
- Everything from an agent is untrusted text. It is displayed as plain text, never as formatting or code.
- Chat IDs must be valid UUIDs before they are used in a link or command. Anything else counts as an unknown chat.
- Commands are started with separate arguments, not a shell string. "Open in terminal" needs a script, so its folder path is escaped.
- Only `codex://threads/` addresses built by the app, `https` links, and file paths can be opened.

## When something goes wrong

| Problem | What happens |
|---|---|
| Database is busy | The helper retries for up to 1 second, then logs it. A tool call returns a clear error to the agent. |
| Database is damaged | The app renames it, starts a new one, and shows a notice. |
| Agent app is not installed | The click shows "Codex isn't installed" or "Claude isn't installed." |
| `claude` or `codex` has moved | Continue fails as described above; Connect agents finds it again. |
| Hook format changes | Unknown fields are ignored. Missing required fields are logged and the event is skipped. |

## Test before building

These are quick, throwaway experiments. Their results decide which path is used.

Experiment 5 is settled. The Swift MCP SDK brings in eight more packages, including networking and encryption, for a helper that uses neither. The few messages needed are written by hand instead.

| # | Question | If it doesn't work |
|---|---|---|
| 1 | Does Codex's `PostToolUse` hook run for MCP tools and include the tool's result, as its documentation says? Does Codex ask before using the tool? | Use the folder match, step 3 of the matching rules |
| 2 | Is Codex's hook `session_id` the ID that `codex://threads/` expects? | Clicking opens the Codex app without a specific chat |
| 3 | Do the helper and hooks work in the Claude desktop app and the ChatGPT desktop app, not only the terminal versions? | Say which one is unsupported before building further |
| 4 | Can a chat be continued in the background while it is open in its app? | Leave the Continue toggle out of version one |

Experiments that touch agent settings use a temporary project folder where possible, and are undone afterwards.

## Testing

- **Rules (`TodoCore`):** automated tests for merging, ordering, clearing, the 2-minute rule, the 10-second delay, chat matching, and text limits, using a temporary database and a controllable clock.
- **Helper:** automated tests that send real MCP messages and saved hook examples from both agents, including malformed ones. Hook tests check that it always succeeds and prints nothing.
- **Concurrency:** 10 helpers writing at once lose nothing.
- **Connecting:** tests on copies of settings files check that existing entries survive connecting and disconnecting.
- **Continue:** tests use a stand-in command to check success, failure, timeout, and quitting.
- **By hand:** all three positions, rolling up, undo, VoiceOver labels, and one full round trip with each agent.

## Not in version one

- **Running prompts.** This is version two, with these agreed defaults: the agent that added the item does the work, you can switch agents, you see and can edit the prompt before clicking Run, and files go to Downloads. Version one already stores prompts and can run an agent in the background, so version two builds on both.
- Handwritten and pixel themes
- Other agents, such as Cursor
- ChatGPT on the web, which cannot reach a local MCP server
- Automatic checks on approve, such as whether tests passed
- Windows, syncing, and sharing
