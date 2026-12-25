# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Changed

- The app is now called Sticky Notes MCP. It was Todo Note. The MCP server is `sticky-notes`, and items are kept in `~/Library/Application Support/StickyNotesMCP`
- The note lives on the desktop. A click on it or on its menu bar icon brings it in front of the other windows, and it goes back when you are done. Pulling out the pin keeps it in front
- Opening the app while it runs also opens its settings, and the note has a gear for them
- Permission requests say what the agent wants to do, with the whole command in the details
- Agents are asked for titles that say what an item is about, and "Done" is not accepted

### Fixed

- Subfolders and Git worktrees showed their own name instead of the project's
- Titles made from an agent's last message showed Markdown signs, stopped in the middle of a sentence, or only said "Done!"
- A page turned near the top of the screen came off lower down, as a second note
- The words of both pages showed on top of each other for a moment after a turn
- The note changed its height as soon as its corner was touched, not when the page had left
- The last week of a six-week month was missing from the sheet while the page turned

### Added

- A paper note that shows what Claude Code and Codex are waiting on you for
- An MCP server with `add_item` and `list_items`, and hooks for both agents
- A window that connects and disconnects the agents and shows every change first
- One button that connects Claude Code and Codex the first time the app opens
- Approving with five seconds to undo, and optionally telling the agent to go ahead
- Five plush creatures that nap on the note, and get up to cross out, tear off and throw away finished items
- Five ready-made styles (classic, ivory, stone, sage and slate), clean typed letters as well as handwriting, and round glasses and sunglasses for the creature
- Motion with weight: items land on the note and make it swing, longer lists swing slower, and a page you turn bends, falls back or leaves
- A web page for the app in `site/`, and scripts that make its pictures from the app
- Settings for paper, pin, pen, creature, sounds and start at login
- A REST API for scripts on the same Mac, off by default
- An icon, the identifier `io.github.razepriv.sticky-notes`, and `scripts/release.sh`, which makes a signed and notarized download
