---
name: copier-agent-workflow-tool-updates
description: Review the agent tooling for upstream changes that affect how this project works (setup.sh pins, llmwiki, Backlog.md, agent CLIs, skills, editor extensions, seeded files): changelogs, template diffs against adapted copies. Use on its recurring schedule, after a method update that moves a pin, or when a tool's release changes its config or MCP tools.
---

# Agent tooling updates

The method's pins (`.agents/tools/setup.sh`) move upstream; a project's own pins move by its
install script or dependency bot. This checks what a bump means.

1. Enumerate the tools from where they are pinned and adapted, never from a list here:
   - the pins in `.agents/tools/setup.sh` (copier, Backlog.md): a bump goes upstream into
     copier-agent-workflow, with a CHANGELOG line; the project's install script for anything
     else;
   - the tools setup.sh installs once at their newest release (gh, llmwiki, the agent CLIs):
     they do not move by themselves. Update with their own updater (`gh` release, `claude
     update`, `npm i -g @openai/codex`); llmwiki: `rm -rf ~/.local/share/llmwiki`, then
     `bash .agents/tools/setup.sh` builds the newest `v*` tag;
   - anthropics/claude-code#31005: once Claude Code reads `.agents/skills/`, the
     `.claude/skills/` entries go (ONE-SHOT in `backlog/tools/stubs.py`, upstream);
   - editor extensions in the devcontainer config;
   - files seeded from an upstream template: `git grep -n '^Seed: '`.
2. Per tool: the upstream changelog from the pinned version to the latest. Note what touches
   features the project relies on (Backlog.md: id locking, config keys, frontmatter fields,
   drafts; llmwiki: schema template, MCP instructions, ingest; extensions: what they display).
3. Per seeded file: diff the upstream template at the new version against the version in
   its `Seed:` line; carry over what applies, then bump the `Seed:` line.
4. Breaking or useful change → fix it now or file a task.
5. Gate green; one commit; the recurring task's status-log note and next `due_date`.
6. Report: per tool, pinned → latest, what matters, what was done.
