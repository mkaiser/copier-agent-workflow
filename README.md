# copier-agent-workflow

A working method for coding agents (Claude Code, Codex, Cursor, …), as a
[copier](https://copier.readthedocs.io) template:

- **AGENTS.general.md**: portable rules (style, git in a shared worktree, docs, verifying).
- **backlog/**: a [Backlog.md](https://github.com/MrLesk/Backlog.md) backlog with its own
  rules, a generated index (`SUMMARY.md`), a validator, ready/blocked as Kanban columns,
  who-can-do-it labels, dependency counters, epics and events, and its skills.
- **.wiki/tools/**: keeps an [LLM wiki](https://github.com/microsoft/llmwiki) (the agents'
  knowledge store) in step with docs and code.
- **Skills** (Agent Skills format in `.agents/skills/`, stubs for Claude Code in
  `.claude/skills/`): recurring code and doc reviews, memory sweep, tooling updates, wiki
  cleanup, porting a project, updating the method.

Per project you answer: topic labels, actor labels, cross-cutting labels, docs folder, gate.

## Use

```bash
pipx install copier            # or: pip install copier
copier copy gh:mkaiser/copier-agent-workflow .
```

Then let an agent run the skill **port-method** with you: AGENTS.md, tools (Backlog.md,
llmwiki, the VS Code extension `ysamlan.vscode-backlog-md`), gate wiring, migrating the existing
todo list, wiki, recurring tasks.

Update later with the skill **method-update** (`copier update` in a temporary worktree,
because copier refuses a dirty tree). CHANGELOG.md lists what each version needs by hand.

## Requirements

Python 3, git, Node.js (Backlog.md CLI), copier ≥ 9.

## Licence

MIT
