# Changelog

Per version: what changed, and what a project must do by hand on `copier update`
(skill method-update).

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
