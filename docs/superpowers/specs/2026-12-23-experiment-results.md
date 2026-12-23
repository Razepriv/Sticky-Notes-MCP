# Experiment results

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
