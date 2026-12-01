# Changelog

Per version: what changed, and what a project must do by hand on `copier update`
(skill method-update).

## v0.4.0

From the first project that vendors a shared layer on the method (an EDA rule set as a git
subtree, with its own backlog, skills and wiki):

- Tools run in their own copy's root (`backlog/tools/../..`, `.wiki/tools/../..`) from any
  directory, and use index paths relative to it: a layer vendored into a subfolder checks
  itself (`python3 shared/backlog/tools/check.py`, also `--staged`).
- `skill_dirs` (copier question, `backlog/config.yml`): skill folders of a vendored layer;
  `stubs.py` writes their stubs in `.agents/skills/` and `.claude/skills/`, `check.py`
  checks them. The project's own skills win a name; a layer's stubs are never exposed.
  `check.py` reports a stub whose skill is gone.
- `.githooks/pre-commit` ships the precommit (summary + both checks); enable per clone with
  `git config core.hooksPath .githooks`.
- `.wiki/tools/check.py`: a named folder covers only the files directly in it; the method's
  own files (backlog/, .agents/, .claude/, .wiki/, AGENTS.workflow.md, .copier-answers.yml)
  never warn; pages in `wiki/queries/` count too.
- AGENTS.workflow.md: "open source" covers what the project adds, a proprietary toolchain is
  AGENTS.md's call; a decision log AGENTS.md names may carry dates; wikis of a vendored
  layer are read through their own MCP server, findings for them go upstream.
- copier-agent-workflow-close-session: asks about drafts where AGENTS.md says so.
  copier-agent-workflow-review-code: "code" is what AGENTS.md *Code* names (also a CAD design).
- port-method: `skill_dirs`, `.githooks`, sudo for a global npm install, guard hooks must
  match the llmwiki MCP tools. README: `uvx copier`, vendored layers. Gate help: examples.

Manual:
- `backlog/config.yml` is never overwritten: add `skill_dirs: []` (or the layer's folders),
  then `python3 backlog/tools/stubs.py`.
- `git config core.hooksPath .githooks` (install script); remove a hand-made hook that runs
  the same three commands.
- A project that wrote stubs for a vendored layer by hand: list its folder in `skill_dirs`,
  delete the hand-made stubs' generator, run `stubs.py`.

## v0.3.0

- Every skill of the template is named `copier-agent-workflow-<name>` (folder and `name:`):
  `backlog-housekeeping`, `close-session`, `doc-round`, `memory-sweep`, `method-update`,
  `port-method`, `review-code`, `tool-updates`, `wiki-cleanup`. The prefix tells them apart
  from a project's own skills and keeps a project skill of the same name from clashing.
  Doc filenames a skill names (`backlog/docs/review-code.md`, `review-docs.md`) stay.
- `backlog/.gitattributes`: backlog files are LF, also in repos where Windows tools write CRLF.

Manual:
- `copier update` removes the old skill folders and writes the new ones; a skill the project
  changed shows as a conflict: carry the change over to the new folder.
- `git grep -nE '\b(backlog-housekeeping|close-session|doc-round|memory-sweep|method-update|port-method|review-code|tool-updates|wiki-cleanup)\b'`
  and rename each reference to a template skill (AGENTS.md, docs, the descriptions of the
  Recurrent tasks, which name their skill); a project skill of the same name stays.
- `python3 backlog/tools/stubs.py`, then delete stubs left under the old names
  (`.agents/skills/<old>/`, `.claude/skills/<old>/`) where copier did not remove them.
- `git add --renormalize backlog/` once, if the backlog was committed with CRLF.

## v0.2.1

- AGENTS.workflow.md, *LLM wiki*: how to use llmwiki's MCP server: which tools read (allowed
  without asking), `wiki_lint` before a wiki commit, the writing ones ask; the server hands
  `.wiki/AGENTS.md` over at session start.
- port-method: llmwiki is not pinned (its newest release); the read-only MCP tools go in
  Claude Code's `permissions.allow`.

Manual: where the server is registered, allow its read-only tools in
`.claude/settings.json` (port-method step 2); an install script that pins llmwiki may
switch to its newest release.

## v0.2.0

From the first migration of a large project (63 items, 29 plans, a wiki, project skills):

- `AGENTS.general.md` is `AGENTS.workflow.md`, and says it is never edited in a project.
  "No backwards compatibility" is about the code; users' data stays the project's call.
- `.agents/AGENTS.skeleton.md`: the AGENTS.md skeleton, written even where AGENTS.md exists.
- `stubs.py` writes Claude Code stubs for every skill in `.agents/skills/`, a project's own
  included; `check.py` skips `backlog doctor` where the Backlog.md CLI is missing (CI).
- port-method: the llmwiki build and MCP registration, moving Claude-only skills, excluding
  the template's tools from the project's linters, how plans, section heads and dated runs
  migrate, proving nothing was dropped, a wiki schema split instead of cut.
- README: `copier copy --vcs-ref --defaults --overwrite`, and what each flag does here.
- Leftovers of the template's origin project removed from the Release milestone, review-code
  and doc-round; wiki-cleanup says `wiki_fix` needs llmwiki v1.1.0.
- `backlog/AGENTS.md`: a doc a skill names by path keeps that filename.
- `copier.yml`: `_skip_if_exists` anchors `/AGENTS.md`. Unanchored, it matched
  `backlog/AGENTS.md` too, so an update never refreshed the backlog's rules; this update does.

Manual:
- `git grep -l AGENTS.general.md` and change each reference to `AGENTS.workflow.md` (the
  root AGENTS.md's `@` include first); `git rm AGENTS.general.md` if copier left it.
- `python3 backlog/tools/stubs.py`: rewrites the Claude Code stubs of `.agents/skills/`.
- The Release milestone is never overwritten: if it still names `make prepare-release`,
  replace its description.

## v0.1.0

First version: AGENTS.general.md; backlog/ on Backlog.md (rules, tools, skills
backlog-housekeeping and close-session, generated SUMMARY.md, statuses Blocked/Ready/WIP/
Built/Done, topic/actor/cross-cutting labels, epics and events, recurring tasks); .wiki/tools/
check.py; skills review-code, doc-round, memory-sweep, tool-updates, wiki-cleanup,
port-method, method-update.

Manual: none (first copy: skill port-method).
