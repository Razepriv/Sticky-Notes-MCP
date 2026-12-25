# Experiment results

> Written when the app was still called Todo Note. It is now Sticky Notes MCP.

Checked on 2026-12-23 with Claude Code 2.1.356, Codex 0.157.1, and macOS 27.0.1. The questions come from "Test before building" in the [design](2026-12-23-todo-note-design.md).

Codex's account was at its usage limit until 2026-12-27, so a small local program stood in for its model. Codex itself, its hooks, and its MCP connection were real.

| # | Question | Result | What was seen | What it means |
|---|---|---|---|---|
| 1 | Does Codex's `PostToolUse` hook run for MCP tools and include the result? | Works | The hook ran, contained the item's ID, and carried the chat's ID. The tool is named `mcp__todo_note__add_item`, with an underscore; Claude Code sends `mcp__todo-note__add_item`. | Items are linked to their chat. Whether Codex asks before using the tool in an interactive chat is not checked. |
| 2 | Does `codex://threads/<id>` open the chat named by the hook's `session_id`? | Not checked yet | | |
| 3 | Do the helper and hooks work in the desktop apps? | Claude: partly checked. ChatGPT: not checked yet. | MCP servers from Claude Code's user settings are loaded in Claude desktop chats, and hooks run there. Todo Note itself has not been run there. | Todo Note can be connected once, in Claude Code's user settings. |
| 4 | Can a chat be continued in the background while it is open in its app? | Not checked yet | With the chat closed, `claude -p --resume` and `codex exec resume` both kept the same chat ID. | |
| 5 | Is the Swift MCP SDK worth using? | No | It brings in eight more packages. | The messages are written by hand. |

## Trial with the real helper

The release build of `todo-note` ran with temporary settings and a temporary note.

| Check | Claude Code, real model | Codex, stand-in model |
|---|---|---|
| Adds an item without being told to | Yes: a review item, "Check the wording of welcome.txt" | Not checked: the stand-in always adds one |
| The item is linked to the right chat | Yes | Yes |
| Replying in the chat clears it | Yes | Yes |
| A small question adds nothing | Yes | Not checked |
| Errors in the helper's log | None | None |

The instructions given to agents did not need any changes.

## What Claude Code sends when things don't go smoothly

The final review questioned how the note reacts to denials, interruptions, and subagents. These were recorded with Claude Code 2.1.356, run the way the desktop app runs it.

| Situation | Events, in order |
|---|---|
| You deny a request, which ends the turn | `PermissionRequest`, `Notification` after 6 seconds, `Interrupt` (`permission_denied`). No `Stop`. |
| You deny a request and Claude carries on | `PermissionRequest`, `Notification`, `Stop` |
| You approve a command that then fails | `PermissionRequest`, `Notification`, `PostToolUseFailure`, `Stop`. No `PostToolUse`. |
| You press Stop | `Interrupt` (`stop`). No `Stop`. |
| A background subagent asks for permission after the turn ended | `Stop` listing the running subagent, then `PermissionRequest` with an `agent_id` and the main chat's `session_id` |
| A background subagent reports back | `UserPromptSubmit` with a prompt that begins with `<task-notification>`, then `Stop` |
| Claude asks a question in its own dialog | `PermissionRequest` for the tool `AskUserQuestion`, with the question in `tool_input` |
| You send a prompt in a chat that has a name | `UserPromptSubmit` with the name in `session_title` |

Codex documents the same `Interrupt` event. Its subagents also use the main chat's `session_id`. Neither has been seen in a real Codex chat yet.

## Second trial, after the final review

The release build was tried again with real Claude chats, run the way the desktop app runs them, while watching what the note would show.

| Situation | The note |
|---|---|
| A request is denied after 9 seconds | Shows "Allow Bash?" after about 6 seconds, and clears it at the denial |
| A slow command is approved after 2 seconds | Shows nothing |
| Claude asks in its question dialog | Shows the question, and clears it after the answer |
| A background subagent asks for permission after the turn ended | Shows the request, and clears it when the command finishes |
| A background subagent reports back while a question is open | Keeps the question |
| The user replies | Clears the question or review |

Codex, again with the stand-in model, had its item linked and cleared. No errors were logged.

## For part 2

- **Still to test:** the Codex link, continuing a chat that is open in its app, the ChatGPT desktop app, and a real Codex chat with a denial and a subagent.
- **Approving safely:** changing an item's state must say from which state, and whether it worked. Otherwise an item you answered in the chat during the 5-second undo could still be continued. Undo must apply the one-per-chat rule again.
- **Finishing a continued run:** closing the question and adding the review belong in one transaction. If the agent added its own review, no second one is needed.
- **Noticing changes:** the app needs `PRAGMA data_version` from `TodoCore`, and a timer, because a Codex request appears without a change to the database.
- **Requests that never end:** if a chat is closed for good while a request waits, no event clears it. The app needs a way to dismiss it.
- **A review you approve during a long turn** is followed by a second one when the turn ends.
- **Connecting:** test the exact command the app writes, because a wrong one exits with code 64.

## Checked while planning part 2

These used throwaway settings and home folders. The Codex checks used the stand-in model.

| Question | Result |
|---|---|
| Can `claude -p --resume <id>` run from another folder than the chat's? | Yes, and the messages go to the original chat, not to a copy. |
| What does `codex exec` print? | Only the final reply on standard output. Everything else goes to standard error. |
| What happens when a server is added twice? | `claude mcp add` fails with exit code 1. `codex mcp add` succeeds, but drops the line that lets its tools run without asking. |
| Does Codex read hooks from `~/.codex/hooks.json` in the form the app writes? | Yes. An item was added and linked to its chat. |
| Does the app keep its place while it grows, and sit on the right layer? | Yes: 3 (floating) when always on top, -1 (below normal windows) on the desktop. |
