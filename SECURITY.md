# Security

## Reporting a problem

Please report it privately with [GitHub's private report form](https://github.com/Razepriv/Sticky-Notes-MCP/security/advisories/new), not in a public issue. Say what an attacker could do and how to repeat it.

Only the newest version on `main` gets fixes.

## What Sticky Notes MCP protects against

- Text from agents that tries to be a command, a link or formatting
- Web pages that try to reach the REST API
- Other user accounts on the same Mac that try to read the note or the API token

## What it does not protect against

- Programs that run as you. They can read your files, including the note and the token.
- What an agent does with the permissions you gave it
