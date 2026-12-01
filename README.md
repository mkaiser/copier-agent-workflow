# copier-agent-workflow

A working method for coding agents (Claude Code, Codex, Cursor, …), as a
[copier](https://copier.readthedocs.io) template:

- **AGENTS.workflow.md**: portable rules (style, git in a shared worktree, docs, verifying),
  never edited in a project: a change goes upstream.
- **backlog/**: a [Backlog.md](https://github.com/MrLesk/Backlog.md) backlog with its own
  rules, a generated index (`SUMMARY.md`), a validator, ready/blocked as Kanban columns,
  who-can-do-it labels, dependency counters, epics and events, and its skills.
- **.wiki/tools/**: keeps an [LLM wiki](https://github.com/microsoft/llmwiki) (the agents'
  knowledge store) in step with docs and code.
- **Skills** (Agent Skills format in `.agents/skills/`, stubs for Claude Code in
  `.claude/skills/`): recurring code and doc reviews, memory sweep, tooling updates, wiki
  cleanup, porting a project, updating the method.

Per project you answer: topic labels, actor labels, cross-cutting labels, docs folder, gate,
and the skill folders of a vendored layer (if any).

A project may vendor a shared layer (a subtree or submodule with its own rules, skills and
`.wiki/`); the tools run in their own copy's root, so the layer can carry this method too.

## Use

```bash
pipx install copier            # or: pip install copier; or run it as: uvx copier copy ...
copier copy --vcs-ref <tag> --defaults --overwrite gh:mkaiser/copier-agent-workflow . \
    --data project_name=<name> --data 'topic_labels=[...]'   # the questions: copier.yml
```

In a git repository with a clean tree: `--defaults` answers what `--data` leaves open,
`--overwrite` replaces a file the project already has (each shows in `git diff`, and
copier-agent-workflow-port-method merges its project specifics back), except `AGENTS.md`,
`backlog/config.yml`, the milestones and `.wiki/AGENTS.md`, which are never overwritten. The
AGENTS.md skeleton is written to `.agents/AGENTS.skeleton.md` either way.

Then let an agent run the skill **copier-agent-workflow-port-method** with you: AGENTS.md,
tools (Backlog.md, llmwiki, the VS Code extension `ysamlan.vscode-backlog-md`), gate wiring,
migrating the existing todo list, wiki, recurring tasks.

Update later with the skill **copier-agent-workflow-method-update** (`copier update` in a
temporary worktree, because copier refuses a dirty tree). CHANGELOG.md lists what each version
needs by hand.

## Prompts

Paste one into the coding agent, in the project's root.

### Migrate a project

```text
Migrate this repository to the working method copier-agent-workflow
(https://github.com/mkaiser/copier-agent-workflow). Read its README and CHANGELOG first.

1. Prerequisites: git, Python 3, Node.js, copier >= 9 (or `uvx copier`), the Backlog.md CLI
   (npm `backlog.md`; a global install may need sudo). Install what is missing, pinned in the
   project's install script if it has one.
2. Survey the repo before copying anything: existing AGENTS.md / CLAUDE.md, the todo list,
   backlog or issue list, the docs folder, the gate (the full check command). Then propose the
   copier answers to me and wait for my OK: project_name; topic_labels (5-12 subjects the
   work falls into); actor_labels (default: agent, agent-live, person); cross_labels;
   docs_dir; gate_command; skill_dirs (skills of a vendored shared layer, if any).
3. If the worktree is not clean, work in a temporary worktree (`git worktree add --detach`)
   and fast-forward afterwards; never stash or commit my uncommitted changes.
4. Run `copier copy --vcs-ref <newest tag> --defaults --overwrite
   gh:mkaiser/copier-agent-workflow . --data <key>=<value> ...` with the agreed answers.
   An existing AGENTS.md is not overwritten: merge it with `.agents/AGENTS.skeleton.md` in
   step 1 of the next point; a file copier did overwrite shows in `git diff`.
5. Follow `.agents/skills/copier-agent-workflow-port-method/SKILL.md` step by step with me
   (AGENTS.md, tools, gate and precommit, migrating the existing backlog without dropping
   anything, wiki, recurring tasks). Commit after each step; push only when I say so.
6. Report what is done, what is left for me, and any decision you had to guess.
```

### Update to a newer version

```text
Update this repository's working method to the latest copier-agent-workflow release, following
`.agents/skills/copier-agent-workflow-method-update/SKILL.md`.

1. Current version: `_commit` in `.copier-answers.yml`. Latest: the newest tag of
   https://github.com/mkaiser/copier-agent-workflow (`git ls-remote --tags`).
2. Read CHANGELOG.md for every version in between and show me the manual steps and any new
   copier questions before changing anything.
3. Update in a temporary worktree (copier refuses a dirty tree), resolve conflicts keeping
   this project's adaptations, run `python3 backlog/tools/stubs.py`,
   `python3 backlog/tools/derive.py`, the CHANGELOG's manual steps and the gate.
4. Commit there, fast-forward the main worktree, remove the temporary worktree. Push only
   when I say so.
5. Report: old -> new version, manual steps done, conflicts and how you resolved them.
```

## Requirements

Python 3, git, Node.js (Backlog.md CLI), copier ≥ 9.

## Licence

MIT
