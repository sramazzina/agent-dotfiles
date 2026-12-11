# opencode adapter notes (partly implemented)

Implemented: the global `AGENTS.md` link (`lib/agents.sh`, `link_all`). Not implemented: the dev profile through `instructions`, and the MCP translation.

Facts from the design spec section 3, checked 2026-11-23. Re-verify before building.

- **Global instruction file:** `~/.config/opencode/AGENTS.md`. If absent, opencode falls back to `~/.claude/CLAUDE.md`.
- **Imports:** no `@` syntax; extra instruction files are listed in the `instructions` array of `opencode.json`.
- **Skills:** reads both `~/.claude/skills` and `~/.agents/skills` (Agent Skills `SKILL.md` format).
- **Config / MCP:** `opencode.json`. Verify key names against the schema at `https://opencode.ai/config.json`.

## Requirements for an adapter

- Done: `install.sh --only agents` links `${XDG_CONFIG_HOME:-$HOME/.config}/opencode/AGENTS.md` to the neutral `AGENTS.md` (the clone's file; `~/.dotfiles/AGENTS.md` when installed from the anchor), so opencode no longer falls back to `~/.claude/CLAUDE.md` and does not inherit Claude-only rules (model routing, Claude workflow skills). An existing real file is backed up first; other files in that directory (for example `service.json`) are never touched. `--check` reports it like the other links. A running opencode reads the file at start: restart the service (`opencode service restart`) or the herdr-started opencode sessions to pick it up. An opencode-specific routing may come later.
- Dev profile per project: add `profiles/dev.md` via `instructions` in the project's `opencode.json`.
- MCP: translate `mcp/servers.json` (neutral) into opencode's format; apply the `agents.opencode` override block if one is added.

## Caveats

- Skill de-duplication: opencode reads both skill directories, so linking skills into both `~/.claude/skills` and `~/.agents/skills` can load duplicates. The Claude adapter links only into `~/.claude/skills`.
- Symlink support for instruction files and skills is undocumented: test it.
- License MIT, actively released (Nov 2026).
