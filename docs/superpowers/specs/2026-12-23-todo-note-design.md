# Sticky Notes MCP: version one design

Date: 2026-12-23
Status: approved. Part 1 (the engine) is built.
Name: **Sticky Notes MCP** (app), `sticky-notes` (helper). It was called Todo Note until 2026-12-25.

## Summary

Sticky Notes MCP is a yellow sticky note for the Mac that shows what your coding agents are waiting on you for. Claude Code and Codex add items to it automatically. You click an item to open the chat it came from, check the work, and approve it.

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
| Look | A real paper note you can handle (changed on 2026-12-24 from classic Mac Stickies) |
| Running prompts | Version two |

## Architecture

There are three units in one Swift package, with no third-party code.

| Unit | What it does | Depends on |
|---|---|---|
| `TodoCore` (library) | Item model, database, and every rule about adding, merging, clearing, and ordering items | SQLite (built into macOS) |
| `sticky-notes` (command-line helper) | Receives items from agents, in two modes: `mcp` and `hook` | `TodoCore` |
| `StickyNotesMCP.app` (the note) | Draws the note, opens chats, approves, continues agents, connects agents | `TodoCore` |

```
Claude Code ─┬─ MCP tool call ──▶ sticky-notes mcp ──┐
             └─ hook event ─────▶ sticky-notes hook ─┤
                                                  ├─▶ SQLite ◀──▶ StickyNotesMCP.app
Codex ───────┬─ MCP tool call ──▶ sticky-notes mcp ──┤
             └─ hook event ─────▶ sticky-notes hook ─┘
```

The helper and the app never talk to each other directly. They share the database, so items are saved even when the note is closed.

The helper ships inside the app at `StickyNotesMCP.app/Contents/Helpers/sticky-notes`. The app is built on this Mac, copied to `/Applications`, and targets macOS 26 or later.

### Approaches considered

- **The app hosts the MCP server.** One part fewer, but agents could not add items while the note is closed.
- **Electron.** Easier to bring to Windows later, but heavy for a small note. Windows is not a goal for this version. `TodoCore` keeps its rules separate from the interface.

## Data

Database: `~/Library/Application Support/StickyNotesMCP/items.sqlite`, in WAL mode so several helpers can write at once. The app reads the note once a second. That is a handful of rows, and it also makes a Codex request appear on time, which changes nothing in the database.

### Items

| Field | Notes |
|---|---|
| `id` | UUID |
| `kind` | `permission`, `question`, `review`, or `todo` |
| `agent` | `claude` or `codex` |
| `chat_id` | Empty until the chat is known |
| `folder` | Shown in the dialog. Up to 1,024 bytes, without a slash at the end |
| `title` | Up to 80 characters |
| `question` | Up to 300 characters |
| `details` | Up to 4,000 characters |
| `prompt` | Up to 8,000 characters |
| `link` | An absolute file path or an `https` address, up to 2,000 characters. Anything else is left out, and the agent is told. |
| `tool_name`, `subagent_id`, `visible_at` | Only for `permission` items: the tool asked for, the subagent that asked, and when the item may appear |
| `source` | `tool` or `hook` |
| `marker` | A short status such as "Couldn't continue" |
| `state` | `open`, `continuing`, `approved`, or `cleared` |
| `created_at`, `updated_at`, `closed_at` | |

Text over the limit is shortened with an ellipsis and never rejected. Control characters and characters that change the text direction are removed first, and a limit also allows at most 16 bytes per character. A title with nothing left to show is an error for the agent.

Closed items are deleted after 30 days, and so are chats with no items and no events for 30 days. The database's `user_version` is 1, so later versions can tell what to upgrade.

### Chats

One row per agent and chat ID: `chat_name` (shown on the note and in the dialog), `folder`, `turn_started_at`, and `last_event_at`.

### Rules

1. **One status item per chat.** `question` and `review` share one slot per chat, and a newer one replaces the older one. Permission requests are kept separately, one per tool and subagent. The oldest one that is showing covers the chat's other status items, which come back once it is answered.
2. **To-dos are separate.** A chat can have several. Adding one with the same title updates the existing one.
3. **Order.** `permission`, then `question`, `review`, and `todo`. Oldest first within each group.
4. **Six visible.** The rest sit behind "+N more," which expands the note.

## How items arrive

### MCP tools

The helper offers two tools.

**`add_item`** takes `kind` (`question`, `review`, or `todo`), `title`, `folder` (the agent's working folder), and optional `question`, `details`, `prompt`, and `link`. `question` is required when `kind` is `question`. It returns the item's ID. The agent supplies `folder` because the helper cannot rely on its own working directory; the hook's `cwd` replaces it once the item is matched to a chat.

**`list_items`** takes `folder` and an optional `state`. It returns the ID, kind, title, and state of that folder's items. An agent uses it to see what you approved.

The server opens the database for each call, so a chat that has been open for days uses the new file if the app had to replace a damaged one. If it cannot be opened, the agent gets a clear error.

The server's instructions tell agents to add an item when they finish work that needs checking, are blocked on an answer, or find a follow-up task for the user. They also say not to add items for quick replies. The first 512 characters must make sense alone, because [Codex recommends it](https://learn.chatgpt.com/docs/extend/mcp.md).

### Hooks

Both [Claude Code](https://code.claude.com/docs/en/hooks.md) and [Codex](https://learn.chatgpt.com/docs/hooks) support these events. Each runs `sticky-notes hook <agent>` with the event as JSON on standard input.

| Event | What the helper does |
|---|---|
| `UserPromptSubmit`, from you | Clears the chat's `question` or `review`, and any `permission` item that did not come from a subagent, because you are back in that chat. Records when the turn started and the chat's name. |
| `UserPromptSubmit`, automatic | Changes nothing on the note. If no turn is in progress, records its start. |
| `PermissionRequest` | Adds a `permission` item naming the tool. For Claude's own dialogs it says what is asked: the question itself for `AskUserQuestion`, and "Review the plan" for `ExitPlanMode`. |
| `Notification` of type `permission_prompt` (Claude only) | Shows the chat's requests that have been waiting for at least 5 seconds. If its message names the tool of one of them, only that one. |
| `PostToolUse`, `PostToolUseFailure` (Claude only) | Clears the `permission` item for the same tool and subagent. |
| `PostToolUse`, `add_item` only | Also attaches the chat ID to the new item (see below). |
| `Stop` | Clears any `permission` item. If the turn took 2 minutes or more, the chat has no open `question` or `review`, and it got none during the turn that you have already dealt with, adds a `review` item titled with the first line of its last message that has text. |
| `Stop` while a subagent or workflow is still running (Claude only) | Clears only `permission` items that did not come from a subagent. The turn goes on until the last one has reported back. |
| `Interrupt` | Clears any `permission` item and forgets the turn. This is sent when you stop the agent, or deny a request in a way that ends its turn. |

**Automatic prompts.** Claude Code also sends `UserPromptSubmit` when a background subagent reports back or another session sends a message. No field says so, but these prompts begin with `<task-notification`, `<agent-message`, `<cross-session-message`, or "Another Claude session sent a message:".

**When a permission item appears.** Claude sends the `Notification` only when a request has been waiting for about 6 seconds, so ones you answer immediately never flash up. Codex has no such event, so its items appear after 10 seconds.

To-dos are never cleared by hooks. Only you close them.

While a chat's item is `continuing`, its hooks do only two things: attach new items, and clear the chat's open `question` or `review` when you send a prompt there yourself. The app started that run and records its result itself.

Hooks must never get in an agent's way. The helper always exits with success, prints nothing, stops after 2 seconds, and writes problems to `~/Library/Logs/StickyNotesMCP/helper.log`. The log holds event names and errors, not message text.

### Matching an item to its chat

An MCP server is not reliably told which chat called it. Codex does not document any identifier, and Claude Code's `CLAUDE_CODE_SESSION_ID` can be out of date after `/clear`. Hooks do receive the chat's `session_id`, so the hook is the source of truth for both agents.

1. `add_item` saves the item and returns its ID.
2. The `PostToolUse` hook for that call receives both the `session_id` and the returned item ID, and attaches one to the other. Rule 1 is applied at this point.
3. **If that hook does not arrive,** the item stays on the note without a chat, and clicking it opens the agent's app without a specific chat. The helper never guesses, because attaching an item to the wrong chat could clear that chat's own item.

### Chat names

- **Claude Code:** `session_title`, which it sends with each prompt when the chat has a name. For other events, the latest `customTitle` in the session's transcript file. That format is not documented, so it may change.
- **Fallback, and Codex:** the folder name plus the first 40 characters of your latest prompt.

## The note

### Look

Changed on 2026-12-24, when the user asked for a very realistic, interactive note. It is a sheet of yellow paper on a pad, held by a red pin, with a shadow, a curled corner, and pen handwriting (Bradley Hand for titles, Noteworthy for small and long text, the system font as fallback). It is 252 points wide and grows with its content. It looks the same in light and dark mode.

The paper, the pin, and everything that leaves the note are drawn with Metal. The shader is compiled when the app starts, so building needs no Metal toolchain. On a Mac without Metal the note is plain yellow. Nothing is drawn while nothing moves.

| Part | How it behaves |
|---|---|
| Pin | Click to pull it out (On the desktop) or push it in (Always on top). It is not there in Menu bar only. |
| Drag | The note hangs from its pin and swings |
| Approve | A pen ticks the box and crosses out the title. A ring beside **Undo** empties in 5 seconds. |
| Approved | The line is torn off, crumpled, and falls to the bottom of the screen |
| Roll up | The paper winds up into a tube |
| Corner | Click it, or pull it, to peel the page off. The star chart is under the list, and the list is under the star chart. |
| Flags | Red for a permission request, blue for a question, green for a review. The row says the same in words. |

With **Reduce motion** on, nothing swings, falls, or peels. The corner then changes the page at once.

Each row has an approve box (except `permission` items, see Approve), the title, and a smaller line with the agent and the status ("needs your yes," "needs permission," "needs your answer" for a question dialog, "ready to review," or "to do"). Except on to-dos, the chat's name is on a line of its own, because in the Claude app it is how you find the chat. An arrow appears when there is more to show, and always on `permission` items. An empty note says "Nothing waiting.", or "All clear!" with a star if today's star was earned.

### Creature

A plush creature sits on the paper's top edge. It crosses out an approved title with its pen, and after the undo time it tears the line off, crumples it, and throws it. It has one queue, so its moves never overlap. The approval is saved before the show starts, and a row leaves by itself after 10 seconds, so the show can never hold one up. With Reduce Motion it keeps still.

### For whom

Each row also shows who or what the item is for, if the agent said so (`for` in `add_item`), and the project and chat it came from.

### Stars

Clearing the note earns one foil star a day, however the last item went. The star chart shows this month. There are no points for each item, nothing for being quick, and no streak to lose: the note is for checking an agent's work, and a score would reward approving without looking. A note that is empty because its file was damaged earns nothing. The days are kept in the app's settings, for a year.

### Actions

| Action | Result |
|---|---|
| Click a Codex item | Opens `codex://threads/<chat_id>` |
| Click a Claude item | Brings the Claude app to the front; the session name is on the row |
| Click a to-do | Opens the mini dialog |
| Click the arrow | Opens the mini dialog |
| Click the approve box | Approves the item |
| Click the pin | Switches between Always on top and On the desktop |
| Click or pull the bottom right corner | Peels the page off |
| Double-click the top bar | Rolls the note up to a strip reading "3 waiting" |
| Drag the top bar | Moves the note; its position is remembered |
| Right-click | Opens the menu |

### Mini dialog

It shows the title, question, details, chat name, and folder. Depending on the item, it has these buttons:

- **Open chat**
- **Open in terminal** (Claude only): runs `claude --resume <chat_id>` in the item's folder
- **Copy prompt**, below the full prompt
- **Show file** or **Open link**: files are revealed in Finder, not opened, and links show their full address first
- **Approve**, or on `permission` items **Dismiss**, which takes the item off the note without answering it. If a chat is closed for good while a request waits, nothing else would ever clear it.

### Menu

- **Where it lives:** Always on top (default), On the desktop, or Menu bar only
- **Continue after approve:** off by default
- **Connect agents…**
- **Open at login:** turned on once, the first time the app runs from the Applications folder. After that it is the user's choice.
- **Settings…:** paper color and type (plain, ruled, grid, dotted), pin and pen color, creature (cat, bunny, bear, frog, dragon, or nobody), its fur, outfit and name, sounds and volume, and the choices above
- **Quit**

The app has no Dock icon. In "Menu bar only," the note opens from a menu bar icon that shows the count. Rolling up applies to the other two modes.

## REST API

Added on 2026-12-25, for the user's own scripts. It adds, reads and closes items in the same database, at `http://127.0.0.1:47823/v1`, while the app is open. `docs/openapi.yaml` describes it. The rules are in `TodoCore/API.swift` and are tested without a network.

## Approve

`permission` items have no approve box, because a permission pop-up can only be answered in the agent's own app. Clicking one opens the chat, and the item clears when the agent moves on. The rest of this section covers the other three kinds.

### Toggle off

The row is crossed off, with **Undo** for 5 seconds, then disappears. Only then is the item saved as `approved`. If you quit the app during those seconds, it is saved at once. If you reply in the chat during them, the item is cleared as usual.

### Toggle on

For `question` items with a known chat, the app also continues the agent once the 5 seconds have passed. The row shows the agent's actual question, so you can see what you are approving. The item becomes `continuing` and shows "Working…"

- Claude: `claude -p --resume <chat_id> "<message>"`
- Codex: `codex exec resume <chat_id> "<message>"`
- Message: `Approved by the user. Go ahead with: "<question>"`

| Outcome | Result |
|---|---|
| Succeeds | Becomes a `review` item with the agent's reply as its details, unless the agent added a `question` or `review` itself during the run, even one you have closed since |
| Fails, or runs over 30 minutes | Is stopped, returns as the original question marked "Couldn't continue," and the chat opens. If the chat has got a newer `question` or `review` by then, even one you have closed since, the original question is closed instead |
| App quits, or you reply in the chat, during the 5 seconds | Nothing is sent |
| App quits while it is running | The agent is stopped. The item returns as `open`, marked "Couldn't confirm it finished." After a crash, the same happens at the next launch. |

A chat is continued for one question at a time. If you approve another one in the same chat meanwhile, it stays crossed off, with **Undo**, until the first is done. A question that a permission request from its chat covers also waits, and is back on the note, still crossed off, once the request is gone. Until it is sent, you can take it back in three ways: **Undo**, a reply in the chat, or turning the toggle off, which only closes the item.

The agent runs with your normal permission settings. The app never passes a flag that skips permissions. Nobody can answer a permission pop-up during such a run, so if the agent needs one, its reply says so.

For `review` and `todo` items, and questions with no known chat, Approve works the same whether the toggle is on or off.

## Connecting agents

The first time the app opens from the Applications folder, it offers one button that connects every agent it finds. The window lists the changes, and nothing changes until the user presses the button. It comes once, and not at all if every agent found is already connected.

**Connect agents…** has a Connect and a Disconnect button for each agent.

1. The app asks your login shell for its `PATH`, remembers it, and finds `claude` and `codex` there.
2. It shows the exact changes it will make and waits for you to confirm.
3. It copies each file it will edit to `<file>.bak-<timestamp>`.
4. It adds the MCP server with the agent's own command: `claude mcp add --scope user` or `codex mcp add`. An earlier entry is removed first, because Claude refuses to add a name twice.
5. It adds its hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`, leaving everything else in place.
6. It lets the agent use Sticky Notes MCP's own two tools without asking each time. Otherwise every new item would trigger a permission pop-up. No other permission changes.

The hooks to add are every event in the [Hooks](#hooks) table. Codex stops an `Interrupt` hook after 1 second unless it is given more, so that one gets a timeout of 3 seconds.

If a settings file cannot be read as valid JSON, the app changes nothing and says so. Disconnect removes only Sticky Notes MCP's own entries. If a step fails after the first change, the window says what failed, shows "Partly connected", and names the copies. Connect then finishes the job, and Disconnect takes everything out. Disconnect always takes the hooks out, even if the agent's command is gone. Codex asks you to review new hooks with `/hooks`, so the app reminds you to do that.

## Privacy and safety

- The app and helper make no network requests. Continuing an agent uses that agent's own connection.
- The REST API is off until the user turns it on. It listens on `127.0.0.1` only, needs a token from a file that only the user can read, refuses anything a web page sends, and cannot approve items.
- Titles, questions, details, and prompts are stored unencrypted on this Mac. File permissions (`0600`) limit them to your user account.
- Everything from an agent is untrusted text. It is displayed as plain text, never as formatting or code.
- Chat IDs must be valid UUIDs before they are used in a link or command. Anything else counts as an unknown chat.
- Commands are started with separate arguments, not a shell string. "Open in terminal" needs a script, so its folder path is escaped.
- Only `codex://threads/` addresses built by the app, `https` links, and file paths can be opened.

## When something goes wrong

| Problem | What happens |
|---|---|
| Database is busy | The helper retries for up to 1 second, then logs it. A tool call returns a clear error to the agent. |
| Database is damaged | The app renames it to `items-damaged-<time>.sqlite`, starts a new one, and shows a notice. Helpers use the new one from their next call. |
| Agent app is not installed | The click shows "Codex isn't installed" or "Claude isn't installed." |
| `claude` or `codex` has moved | Continue fails as described above; Connect agents finds it again. |
| Hook format changes | Unknown fields are ignored. Missing required fields are logged and the event is skipped. |

### Known limits

- A prompt from a schedule or `/loop` looks exactly like one you typed, so it clears the chat's question or review.
- No event says that you granted a request. If you take longer than the delay to approve a slow command, its item stays until the command finishes. In Codex this also happens when you approve it immediately.
- Two requests for the same tool by the same agent at once count as one, which has been waiting since the first.
- If the app crashes while it is continuing an agent, that agent keeps running until it is done. Its item says "Couldn't confirm it finished."
- Stopping an agent also stops what it started: politely first, and by force after 3 seconds. A program the agent put in a session of its own is out of reach, so only the agent can stop it.

## Test before building

These are quick, throwaway experiments. Their results decide which path is used.

Experiment 5 is settled. The Swift MCP SDK brings in eight more packages, including networking and encryption, for a helper that uses neither. The few messages needed are written by hand instead.

| # | Question | If it doesn't work |
|---|---|---|
| 1 | Does Codex's `PostToolUse` hook run for MCP tools and include the tool's result, as its documentation says? Does Codex ask before using the tool? | Items from that agent open its app without a specific chat |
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
- Pixel theme, and star charts of earlier months
- Other agents, such as Cursor
- ChatGPT on the web, which cannot reach a local MCP server
- Automatic checks on approve, such as whether tests passed
- Windows, syncing, and sharing
