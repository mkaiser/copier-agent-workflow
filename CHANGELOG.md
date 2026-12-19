# Changelog

Per version: what changed, and what a project must do by hand on `copier update`
(skill copier-agent-workflow-update). Each version is an annotated tag (`git tag -a vX.Y.Z -m vX.Y.Z`):
`git describe` sees only those.

A rename of something projects own (a status, a label, a file name) ships a migration
(`_migrations` in copier.yml, a script under `.agents/tools/`, idempotent), so `copier update`
moves every project that crosses the release; "Manual:" is only for what needs judgment.

## Unreleased

## v0.29.11

- setup.sh: PyMuPDF installs where the system Python is externally managed (PEP 668: Debian,
  Ubuntu), with `--break-system-packages` on the `--user` install. Before, pip refused it there,
  and setup.sh exited 1 on every run, a fresh devcontainer's postCreate included. The flag only
  lets pip write the user site; PyMuPDF has no dependencies, so it shadows no distribution package.
  Manual: drop a project's own workaround (e.g. `PIP_BREAK_SYSTEM_PACKAGES` in the devcontainer).

## v0.29.10

- backlog/AGENTS.md: Backlog.md 2.0's lists and searches stop after 50 entries; `--max-count 500`
  shows all. Before, an agent listing a longer backlog missed the rest. The upload skill's list
  asks for all.
- backlog/AGENTS.md: the section the 2.0 CLI writes into AGENTS.md is shortened to one line
  instead of committed as it is: the guide it points to contradicts this file. The CLI leaves the
  short text while the markers and the version line stay.
  Manual: in AGENTS.md, replace the text between the `BACKLOG.MD GUIDELINES` markers, below the
  version line, with "The rules are `backlog/AGENTS.md`; this section is kept for the Backlog.md CLI."

## v0.29.9

- Backlog.md 2.0: the tools in backlog/tools/ read the task files it writes (the nested
  `workflow_history` and `field_updated_at`). Before, every task the 2.0 CLI had created or edited
  failed check.py with "unparsed frontmatter line", and with it the commit. setup.sh installs the
  newest Backlog.md, so a project has 2.0 from its next container start on.
- check.py fails a `statuses` list that ends in Done, and a task file in `backlog/completed/`:
  Backlog.md 2.0 takes the last status for the finished one and, on its first run, moves such
  tasks from `archive/tasks/` there, where their ids are no longer reserved.
  Manual: update to this version before Backlog.md 2.0 runs in the project; the first 2.0 command
  adds a Backlog.md section to AGENTS.md: commit it.

## v0.29.8

- Skill copier-agent-workflow-close-session turns the keep-alive off (skill
  copier-agent-workflow-keep-alive-off) after the commit, before the report. Before, a closed
  session went on pinging every 30 minutes until somebody stopped it. A close that stops earlier
  (a red gate, an open question) keeps its job.

## v0.29.7

- Skill copier-agent-workflow-backlog-housekeeping, audit mode: it searches the dependencies over
  all open tasks (missing and outdated links, cycles, duplicates, needs that several tasks share
  or an open task delivers), and takes every open task when a full audit is asked for. Before, it
  only removed archived tasks from `dependencies` and always skipped recently updated ones.

## v0.29.6

- setup.sh, in a container, trusts a clone that a bind mount shows as another user's (a Windows
  folder's, as root's) in git's system config, before the steps that use git. Before, only
  `postAttachCommand` did, after `postCreateCommand`: on the first start setup.sh skipped the git
  hooks, the executable bits and `gc.auto` without a word. Outside a container, or where sudo
  cannot, it warns and changes nothing.

## v0.29.5

- setup.sh repairs, before any install, the parents Docker created root-owned for a bind mount
  under `$HOME` (`sudo -n chown`, that directory alone, never a mount or its content), and warns
  only where sudo cannot. Before, it only warned, after every install into `~/.local` had failed:
  a devcontainer of the project's own (`own_devcontainer`, no Dockerfile from the template) that
  mounts below `~/.local/share` (OpenCode, Kilo) left the whole toolchain uninstalled.

## v0.29.4

- The OpenCode and Kilo guard plugins see MCP tool calls as MCP calls, with their arguments
  (`call.mcp`, `call.paths()`: every string). OpenCode 2 runs MCP tools only inside its Code
  Mode `execute` tool; each nested call passes the permission `evaluate` hook named
  `<server>_<tool>` with resources `["*"]`, so the guard saw the name but no argument: the plugin
  now forwards the check's `metadata`, whose `input` holds the MCP tool's arguments. Kilo's
  `tool.execute.before` carried the arguments but nothing marked an MCP tool: the plugin now asks
  Kilo's running MCP server list (`client.mcp.status()`) and sends `mcp: true` for a
  `<server>_<tool>` name (a failing list refuses the call). Verified with a guard module blocking
  one MCP tool and one argument, on OpenCode 2.5.1 (through `execute`) and Kilo 7.9.0 (direct
  and through its experimental Code Mode), and a shell command blocked inside a subagent of each.

## v0.29.3

- `commit.py` prints a passed hook's output only where a line warns (`warn`, any case), then the
  commit's stat; a failed hook prints everything, `--verbose` always. An agent reads every line
  a command returns: a commit cost ~1-3k tokens of check chatter, now ~100.

## v0.29.2

- `check.py --staged` runs the full ignore-rule check (every tracked method file against every
  `.gitignore`) only when the commit stages a `.gitignore`; the gate (`check.py`) always does.
  On a slow file system (a Windows drive over 9p) it took 4-13 s of every commit. The new skill
  entries are still checked on each commit.
- `backlog_files.staged_entries` reads each set of staged files once per process: check.py asked
  for the task files up to six times.
- `setup.sh` sets `gc.auto 500` (git's default 6700) unless the project set its own: thousands of
  loose objects made every read of a recent commit, tree or task file a file open; measured on a
  9p mount, `stale_index.py` took 15.5 s with 5,465 loose objects and 1.5 s once packed.
Manual: in an existing clone with many loose objects (`git count-objects -v`), pack them once:
`git maintenance run --task=loose-objects`, twice (the second run deletes what the first packed).

## v0.29.1

- `commit.py` builds its temp index from a copy of the shared index reset to HEAD instead of
  `git read-tree HEAD`: read-tree leaves no stat data, so `git commit` re-hashed every tracked
  file (measured ~23 s in a 37 MB tree, before the hook even started); the copy keeps it
  (3.7 s). A hand-built temp index pays the same cost.

## v0.29.0

- `.agents/tools/commit.py` (git): the one way an agent commits from a shared worktree. It
  takes the repository's commit lock (an flock on `<git common dir>/agent-commit.lock`, dropped
  by the system when its holder dies), then builds a temp index from HEAD with only the named
  paths, commits through the hooks, resets every path the commit changed in the shared index and
  shows the commit. Parallel sessions wait in turn (the holder is printed) instead of losing
  `cannot lock ref 'HEAD'` or committing a stale index; a commit made outside the lock is
  retried. `--append <path> <line>` adds a line to an append-only file (a log) on HEAD's copy,
  and to the worktree only once the commit landed, so a retry never doubles it; `--blob <path>
  <file>` replaces the hand-built `update-index --cacheinfo` for a file with another session's
  uncommitted edits. The message is read at the start, so a shared message file is safe.
  AGENTS.workflow.md (Git) names it in place of the hand recipe; stale_index.py's fix points to it.
- `precommit.sh` (git commit): the read-only checks (stale_index.py, check.py --staged, the wiki
  check, mcp.py, devcontainer.py, guard.py --check and --selftest) run side by side after the
  SUMMARY.md render; each output is printed in order, to stderr, every failure named. The hook
  now costs its slowest check instead of the sum.
Manual: commit with `python3 .agents/tools/commit.py -m "<message>" -- <paths>`; a project's own
commit helper or the hand recipe in its docs or skills goes. A project's own pre-commit checks
can run beside the method's (`bash .agents/tools/precommit.sh &` and `wait`), and side by side
among themselves where they only read.

## v0.28.0

- `backlog/SUMMARY.md` opens with *Start now*: the Ready tasks an agent can do (actor label not
  the last of `actor_labels`) and the maintainer's queue (Decision, Go, Hands, a person's Ready
  tasks, a WIP or Verify task whose `requires:` names a `go:` or `hands:` need, with that need),
  each ordered by `priority`, then how many tasks it unblocks, then Next first. The pre-commit
  render keeps it current; next.py stays the live view.
- `priority` (high, medium, low; Backlog.md's field) is required on every open task outside
  milestone Recurring (`check.py`): it is the rating Start now sorts by. backlog/AGENTS.md
  names the field; copier-agent-workflow-backlog-housekeeping rates tasks whose stakes changed
  and records each audited task's priority.
Manual: rate every open task outside Recurring (`backlog task edit <id> --priority
high|medium|low`) before the next commit: check.py names each one without a priority.

## v0.27.0

- `setup.sh` installs PDF tools for the agents reading datasheets and manuals in every project:
  poppler-utils (`pdftotext`, `pdfinfo`, `pdftoppm`) through `sudo -n apt-get`, only when
  `pdftotext` is missing, and PyMuPDF (`import pymupdf`) through `pip install --user --upgrade`.
  Without apt-get or passwordless sudo, or when pip fails (offline, an externally managed system
  Python): a warning, and exit code 1 only when the tool is not installed at all.
Manual: a project that installed poppler-utils or PyMuPDF in its own Dockerfile or setup script
can drop that. PyMuPDF is AGPL-3.0: a project importing it in its own code takes on that licence.

## v0.26.0

- Skills copier-agent-workflow-keep-alive-on and copier-agent-workflow-keep-alive-off: the
  prompt-cache keep-alive switched from the chat. `-on` creates the job from `keepAlive.py`'s own
  hook output (no second copy of the cron or prompt; ping-only on request) and replaces a job of
  the other mode; `-off` deletes it. The hook's context names the off skill.
- `backlog/tools/check.py` (git): fails when an ignore rule matches the method's files: a tracked file
  under its folders (`.agents/`, `.claude/`, `backlog/`, `.wiki/`, the agents' config folders, …;
  `METHOD_PATHS` in backlog_files.py) or an untracked skill entry in `.agents/skills/` or
  `.claude/skills/`. A project `.gitignore` with `.claude/` (Claude Code's local state lives there)
  kept every later skill entry out of the commits, while the entries tracked before stayed, so
  nothing showed it. New `vcs.ignored()`; svn: nothing to check (svn:ignore never hides a versioned
  file).
Manual: a project whose check now fails narrows the rule, e.g. `.claude/` becomes `.claude/*`,
`!.claude/settings.json`, `!.claude/skills/`.

## v0.25.2

- README, *SVN projects*: a large `svn commit` from a Linux container on a working copy on a Windows drive can end
  with `Commit succeeded, but other errors follow` (the commit is on the server, the working copy locked, files
  missing): what it means, the recovery, and how to avoid it. No template file changed.
Manual: none.

## v0.25.1

Found on the first real Subversion project (a working copy on a Windows bind mount, its files owned by root):
- `svn_update.py finish` stopped at the first file (`shutil.copy2` sets times, which such a mount refuses): it
  copies content and executable bits only; a second `finish` after an interrupted one accepts what the first
  wrote. A `__pycache__` folder a migration left in the temporary repository was added to svn: left out.
- `guard.py --write` ran `chmod` on a hook file that was executable already (`.clinerules/hooks/PreToolUse`),
  refused there, and `setup.sh` failed: `chmod` only when the bit is missing.
Manual: none.

## v0.25.0

- **Subversion projects**: a new answer `vcs` (`git`, the default, or `svn`). With `svn` the method works
  in a Subversion working copy without git hooks and without an index (README, *SVN projects*):
  - `backlog/tools/vcs.py` asks the working copy which version control holds it (the nearer of git's
    toplevel and svn's working-copy root) and answers what the tools asked git: tracked files, local
    changes, changes beyond line endings, the executable flag (`svn:executable`), a grep over tracked text
    files, the paths the history removed. `check.py`, `summary.py`, `backlog_files.py` and
    `.wiki/tools/check.py` go through it; `--staged` reads the working copy in svn.
  - `.agents/tools/precommit.sh` is the step before `svn commit`: it refuses a working copy that is behind
    the repository (`svn status -u`: `svn update` first), renders `backlog/SUMMARY.md`, runs the checks and
    the wiki warnings. `--all` (the gate) only warns when behind or when the server is unreachable.
  - AGENTS.workflow.md carries a section *Subversion* in place of *Git* (the file is rendered now; a git
    project's copy is unchanged).
  - Guard module `svn_safe.py`: blocks `svn commit` without paths, `svn revert -R` on the root,
    `svn cleanup --remove-unversioned` / `--remove-ignored`, `svn switch`, `svn relocate`.
  - `.agents/tools/svn_update.py start <tag>` / `finish <dir>` / `abort <dir>`: `copier update` (or
    `--recopy`) in a temporary git repository seeded from the working copy, the result carried back with
    `svn add` / `svn rm`.
  - Not rendered: `.githooks/`, the `.gitattributes` files, `backlog/tools/.gitignore`, `prepush.sh`,
    `stale_index.py`, `git_bypass.py`. `setup.sh` sets `svn:executable` where a file added on Windows
    lacks it. VS Code: `johnstoncode.svn-scm` in place of Git Graph; the template's devcontainer installs
    Subversion and keeps `~/.subversion` (config, saved login) in the host's `~/.subversion-devcontainer/`.
- Guard modules: the shell splitting moved from `git_bypass.py` into `guard.py` (`call.segments()`: the
  commands of a shell text as word lists, `call.name(word)`), so every module reads commands the same way.
  Manual: a project's or a layer's own guard module that imported `_segments` from `git_bypass.py` calls
  `call.segments()` instead.
- Manual (a project in Subversion that used the method before): the first update needs `svn_update.py`
  and `vcs.py` copied in once (README, *SVN projects*, Update), with `--data vcs=svn`; a
  `_skip_if_exists` hook the project owns (`.githooks/pre-commit`, `pre-push`) is removed by the update:
  move checks of its own into the project's gate first.

## v0.24.0

- `backlog/tools/check.py`: a bare `T-####` or old-style `T####` is a task reference only when that
  task exists; others are product names or part numbers (a Jetson module "T5000" failed the check
  since v0.22.0, when ids past T-999 became ids).
- `.wiki/tools/check.py` (no flags): a backticked name of a removed root file is not reported where a
  subfolder still tracks a file of that name (`.gitlab-ci.yml` of an image folder).
- `.agents/tools/rename_label.py <old> <new>`: renames a label in `backlog/config.yml` (`labels`,
  `topic_labels`, `actor_labels`, `cross_labels`) and in every task's and draft's `labels:`, archived
  ones included; idempotent. A changed label answer reached neither (config.yml is `_skip_if_exists`):
  a project renamed hundreds of task files by hand. The update and mainline skills name it.
  `rename_status.py` reads a block list whose items start at column 0.

## v0.23.1

- `.wiki/tools/check.py --staged` (pre-commit): a staged removal or rename of a file a wiki page names warns
  like a change, under the old name (`src/a.txt removed and no .wiki page is staged`); before, the page went
  stale silently until the next wiki cleanup.
- Tests: check.py's findings (duplicate or reused ids, id against file name, long titles, unknown status,
  milestone and label, topic and actor labels, dependencies and parents, duplicate milestones, conflict markers,
  the `T###` form, Recurring without a trigger, config gaps), summary.py (`--stdout`, drafts, tasks without a
  section, an epic's parts, rebased links), next.py (`--actor`, `--all`, epics), stubs.py's two refusals,
  rename_status.py (block and flow lists, `default_status`, CRLF, a failed render) and derive.py (labels at
  column 0, no labels key, CRLF) are tested now. `| grep -q` in the tests reads the whole output first
  (`has`): under `pipefail` an early grep exit failed a writer still writing.

## v0.23.0

- `.claude/settings.json` (mcp.py): a `permissions.ask` rule for `bash .agents/tools/setup.sh`. Auto mode's
  classifier denies the script (it writes the keep-alive rule into the user's settings); an ask rule is resolved
  before it, so Claude Code asks the person instead (measured: from the session's start, not when added during
  one). Skill copier-agent-workflow-update says so.
- `mcp.py --check` compares a JSON file by content: a `.claude/settings.json` re-saved in another layout or
  without its final newline failed the pre-commit hook.
- `init-host.sh` / `init-host.ps1`: a mount source that exists as a file (a file mount) stopped the script, and
  with it the container start; any existing source is left alone now.
- `setup.sh`: a tool installed newer than the release looked up is kept (was reinstalled, a downgrade, on every
  run); llmwiki takes release tags only (`sort -V` ranks `v1.2.0-rc.1` above `v1.2.0`); gh on Debian armhf / i386
  downloads `armv6` / `386` (gh's asset names); `sudo -n npm install -g`: where sudo wants a password, setup.sh
  fails with the reason instead of waiting on a prompt (not reproduced; the containers tested have passwordless
  sudo).
- `backlog/tools/check.py`, new findings: a markdown link to a task file (its name follows the title); a task
  whose `<!-- SECTION:… -->` markers were edited away; a Recurring task's `requires:` of another kind than
  `event:`. Task references in indented code blocks are skipped (a nested list item is not code).
- `summary.py`: a title with `|` or `]` broke its SUMMARY.md row and link; a description's first sentence ended
  at `e.g.` (also `i.e.`, `etc.`, `vs.`, `cf.`).
- `backlog_files.config()`: `statuses` / `labels` written as YAML block lists crashed summary.py and check.py.
- `devcontainer.py --project <missing folder>`: an error line instead of a traceback.
- `keepAlive.py --install` keeps the user's settings.json as `settings.json.bak` before changing it.
- Docs: README (setup.sh stages the executable bits of files already in the index: after `git add`),
  backlog/AGENTS.md (every task has a milestone), check.py's docstring (which files ship executable).

Manual: a link to a task file in a doc or task now fails check.py; write `T-### (brief)` instead.

## v0.22.1

- `.wiki/tools/check.py`: a backticked word without a slash is a path only as a file in the root
  (`Makefile`; a removed one only with an extension), never as a folder: v0.22.0 reported pages
  that write `skills` or `wiki` as words wherever a root entry of that name had ever been removed.

## v0.22.0

- Skill copier-agent-workflow-save-session: a session's state saved without closing it (status
  logs of the tasks worked on, findings into the wiki; no housekeeping, gate or commit). The
  keep-alive job (`.agents/tools/keepAlive.py`) follows it, quiet, on a ping after work and
  names what it wrote: "<date time>: ah ah ah ah, stayin’ alive; saved T-012 (Guard quoting);
  wiki: guard-quoting"; a ping with nothing new since the last save answers "…; nothing to
  save" and costs what it did. A save never commits: its files stay in the worktree. A crash, a compaction or a break no longer loses what
  only the conversation held. `CLAUDE_KEEPALIVE=ping` at session start: pings, never saves.
  The auto mode rule names the new job, and the hook reports an older release's rule as
  missing (it matched by name only, so auto mode would have denied the new job without a word).

- Guard `git_bypass.py` splits a command where the shell does, quotes respected. Missed before:
  `--no-verify` after a heredoc message (`git commit -m "$(cat <<'EOF' … EOF)" --no-verify`), in a
  subshell or `$( )`, on a continued line, abbreviated (`--no-verif`), `git.exe`. Blocked before
  without reason: a multi-line or `;`-holding commit message naming `-n`, `--no-verify` or
  `git update-ref`, `git grep -e --no-verify`, `git log --grep`, `git config get core.hooksPath`,
  `git commit -uno`, `echo git commit-tree …`.
- The guard hook fails closed: a call it cannot read (broken JSON, an unexpected shape) and a guard
  that dies with any exit code (Windows' `python3` store alias: 49) block; Claude Code ran the tool
  on every exit code but 2. stdin is read as UTF-8 bytes (a native Windows python decoded cp1252
  and let the call pass).
- `stale_index.py` covers a submodule pointer (a stale temp index put it back unnoticed: the
  pointer's commit is not in the repository's own object store) and no longer puts every staged
  path on one command line (a commit of some 20 000 files failed with "Argument list too long").
- `backlog/tools/check.py`: no crash on a non-UTF-8 file, or on a form feed or U+2028 in a
  REMOVE-WHEN line; task ids past T-999 are ids (bare references, REMOVE-WHEN); a setext heading
  underline (`=======`) is no conflict marker; a CRLF task blob in the index parses.
  `summary.py` renders a task without a title, with a non-numeric `ordinal`, and a milestone id
  without a number, so check.py's own finding is printed instead of a traceback.
- `devcontainer.py`: a list keeps what one file repeats (`runArgs: [--cap-add, A, --cap-add, B]`
  lost its second `--cap-add`; only an entry an earlier file has is skipped, in `runArgs` none), and
  an array-form lifecycle command in two files is the documented error instead of one merged argv.
- `keepAlive.py --install` keeps a tab indent, an explicit empty `allow` and survives
  `"autoMode": null`; `sessionCost.py` reads `CLAUDE_CONFIG_DIR` (in the devcontainer its
  `history` was empty).
- README and copier.yml: `copier copy` needs `--trust` (the template has a task; copier refused
  the documented command).
- Tests: 15 negated assertions (`! cmd` under `set -e`) could not fail the run; they can now.
- `next.py` lists a Recurring task triggered by an event ("Recurring, on event", with the event):
  it showed in no group, since a `requires:` need blocks it and clearing the need leaves a task
  check.py rejects.
- `check.py` fails a `due_date` that is no ISO date, and `next.py` lists such a task under "Bad
  due_date": `14.12.2099` counted as due today and `next week` never, by string comparison.
- `check.py` finds a dependency cycle, an archived id used twice and an archived task file that
  does not parse itself: `backlog doctor` did, but only where the CLI runs and never in the
  pre-commit run, so two tasks waiting on each other parked for good unnoticed.
- `mcp.py`: the copier answers are found by their `_src_path` (under another file name it rendered
  for claude-code only, without a word); an agent's per-user file is rewritten only when its data
  changes, and the `.bak` of the first change is kept (a re-save in another layout replaced the
  backup with the already merged file); a nested copy's wiki path is absolute in the per-user
  file; a comment or trailing comma in a file mcp.py rewrites (`opencode.json`,
  `.claude/settings.json`, …) is an error naming the file, also for `--check`, not a traceback.
- `cline.py` leaves a shared `providers.json` (or a `globalState.json`) that does not parse as it
  is and names the error: it took a hand edit with a syntax error for a missing file and wrote the
  container's copy over it, API key and base URL gone.
- copier.yml validates its answers: a string where a list belongs (`--data skill_dirs=a/b` wrote
  `["a", "/", "b"]`), an empty or multi-line `project_name`, an absolute `docs_dir` are refused.
  `backlog/config.yml` and the devcontainer base render every answer JSON-quoted, so a name with
  a quote no longer gives invalid YAML and JSONC with copier exiting 0.
- `.wiki/tools/check.py` reports a page naming a renamed file, a removed folder or a removed
  root-level file (`Makefile`), and warns for a summary whose `source_path` is quoted or whose doc
  has a non-ASCII name: all five passed unseen.
- `derive.py` rewrites a `labels:` list whose items start at column 0 (it wrote a second list
  below the old one), adds the key to a task without one, and keeps a CRLF file CRLF.
- `rename_status.py` renames `default_status` too and exits 1 when SUMMARY.md did not render (it
  printed "rendered" after a traceback).
- The pre-push check skips a tip the remote already has (an old tag in `git push --tags` ran the
  checks of that old commit, and its failure could be fixed by no new commit) and checks a commit
  pushed under two refs once.
- CI runs the template test on Node 24: on 22 the import check of the guard plugin files never ran.
- `check.py`: a reference whose brief is not the task's title is a finding (`T-024 (Old name)`
  after a retitle; a note after the title passes, archived task files are left out); `~~~` fences
  and double-backtick spans are code; `REMOVE-WHEN(T-### (brief))` and a project form with
  brackets inside are read; a marker in another spelling (`remove-when (…)`) is named instead of
  skipped; one need as a scalar `requires:` passes, as derive.py and next.py always read it.
- `sessionCost.py`: `overrides` without `claude` on PATH gives its message, not a traceback; a
  transcript line that is no entry is skipped.
- The template's test keeps every temp folder under one that it removes, on a failing run too.
- Docs: the README counted six milestones (five); the port-method skill names OpenCode's and
  Kilo's rendered files, the guard hook and `.agents/guards/git_bypass.py` in the linter exclusions.

Manual: `bash .agents/tools/setup.sh` rewrites the auto mode rule in `~/.claude/settings.json`,
writes the skill's Claude entry and registers the guard's new hook command (commit
`.claude/settings.json`, `.codex/hooks.json`, `.cursor/hooks.json`: `guard.py --check` in the
pre-commit hook fails until then); sessions started before it keep their old keep-alive job.

## v0.21.1

- mcp.py in a linked worktree (`git worktree add`, e.g. the update skill's temporary worktree, where setup.sh runs
  it) leaves the agents' per-user files (Cline's `cline_mcp_settings.json`, Kilo's) as they are: it wrote the
  worktree's paths there, and after `git worktree remove` Cline's and Kilo's MCP servers (llmwiki) pointed at a
  deleted folder until mcp.py ran again in the main worktree. Manual: a project hit by it runs
  `python3 .agents/tools/mcp.py` once in its main worktree.

## v0.21.0

- The agent guard checks every tool that runs commands, not a fixed list: Claude Code's Monitor and
  PowerShell and any tool with a `command` / `commands` / `cmd` argument go through the shell checks (an
  MCP tool also with `script` / `code`); every string argument of an MCP call (Claude `mcp__*`, Cline
  `use_mcp_tool`, Cursor `beforeMCPExecution`) counts as a path. Before, an MCP tool was checked only on
  path-named keys, so an MCP server acting on the host (e.g. opening a document by name) passed a
  protected path. A guard module sees `call.mcp`. Not covered: OpenCode's permission hook passes only
  resources, so MCP arguments never reach the guard there.

## v0.20.0

- The mainline is a skill of its own, copier-agent-workflow-mainline (was part 2b of
  copier-agent-workflow-update): the update skill checks for a newer tag and carries out the
  CHANGELOG's manual steps (still asking about new or changed questions, which an update
  needs); the mainline skill rebases onto the template and asks every question again. Its
  stale-file check leaves a project's own guard modules and skills alone, and it names the
  `mcp.py` re-run in the shared tree after a worktree `setup.sh`.

## v0.19.0

- Mainline: skill copier-agent-workflow-update has a part 2b. On request (or once, by this
  release) it asks every question of `copier.yml` again (current answers preselected), runs
  `copier recopy --force` in a temporary worktree, and reviews every place the project's copy of
  a template file differs from the template with the maintainer: drop, move into a file the
  project owns (`.devcontainer/project.jsonc`, `.agents/mcp.json`, AGENTS.md, a project skill or
  guard module), or keep (and upload). The write-once files (`_skip_if_exists`) are compared with
  a fresh render; files an older release dropped are named and deleted after asking.
- New skill copier-agent-workflow-upload, the other direction: collects the project's
  `upstream` tasks and divergences of method files, applies them generically in a temporary
  clone of the template (CHANGELOG, migration, tests), pushes and releases only after the
  maintainer's OK, then waits on the release (`requires: upstream-release: …`) or brings it back
  by the update skill. AGENTS.workflow.md names it.
- Skill copier-agent-workflow-update asks the maintainer about every new question and every
  question whose choices changed since the recorded version (`copier.yml` diff), and about a
  stored answer that is no longer a valid choice, instead of taking the stored answers through
  `--defaults` unseen (v0.18.0 added `kilo` to `agents`; updated projects were never asked).
  Not on every update: unchanged questions keep their answers.

Manual: once, the mainline: re-read `.agents/skills/copier-agent-workflow-update/SKILL.md` (the
copy loaded before this update is the old one) and follow its part 2b at this tag. A project
with nested copies (`nested_copies`) runs it in each.

## v0.18.5

- `postAttachCommand` adds the workspace folder to git's `safe.directory` (once): a Windows
  folder's bind mount shows up owned by root, and git refused the repository ("detected dubious
  ownership") in every call of the container. It still drops the Windows entries first.
- `setup.sh` warns about a root-owned parent of a bind-mount target under `$HOME` (Docker creates
  missing parents as root), naming the folder to create in the Dockerfile: a project's own
  Dockerfile is written once and misses the skeleton's later `mkdir`s (v0.18.0, v0.18.4).

Manual: a devcontainer rebuild (the base layer changed); a `[mounts] WARNING` from `setup.sh`:
add the folder it names to the Dockerfile's `mkdir -p` run as the user, rebuild.

## v0.18.4

- Kilo gets a project config of its own: `mcp.py` renders `.kilo/kilo.json` (Kilo's schema)
  with the servers and `instructions` of `opencode.json`; the file's other keys stay the
  project's. The Kilo extension warns "Kilo no longer falls back to opencode configuration";
  its CLI still merges `opencode.json`, so the servers stay there too (and an `${env:…}` server
  still never goes into it).
- The Dockerfile skeleton creates `~/.vscode-server/data/User/globalStorage` as the user: the
  Cline chat mount below it made Docker create `~/.vscode-server/data/User` root-owned, where
  VS Code writes its data (observed: the container start failed on
  `mkdir -p ~/.vscode-server/bin` in a project Dockerfile that did not create `~/.vscode-server`).

Manual: with `kilo` in `agents`, commit `.kilo/kilo.json` (`python3 .agents/tools/mcp.py`
writes it) and copy Kilo's own keys from `opencode.json` there (e.g. `disabled_providers`:
Kilo's hosted `kilo` provider); a project Dockerfile (written once) with `cline` in `agents`
needs `mkdir -p ~/.vscode-server/data/User/globalStorage` as the user by hand.

## v0.18.3

- The keep-alive ping (`.agents/tools/keepAlive.py`) answers "2026-12-11 09:41: ah ah ah ah,
  stayin’ alive" instead of "waiting for input": the old text read as the agent waiting on a
  question; date and time tell at a glance when the session idled. The model has no clock, so
  the job runs `date` first: a ping costs two cache reads instead of one, the break-even against
  one cache rewrite moves from ~10 h to ~5 h of idle. The job's prompt still starts with
  `keep-alive:` (CronList and the auto mode rule match it); the rule names the `date` call.

Manual: `bash .agents/tools/setup.sh` rewrites the auto mode rule in `~/.claude/settings.json`;
a running session keeps its old job until it ends.

## v0.18.2

- The pre-commit hook refuses a commit that undoes another one: `.agents/tools/stale_index.py`
  (first in `precommit.sh`) compares each staged file with the commits of the last 24 hours that
  changed it, and a staged copy equal to one's copy BEFORE it (absent included) that the
  worktree does not hold fails the commit, naming the path and the commit (an undo made in the
  worktree too, `git rm` or an edit back, is deliberate and passes). The trap: a temp index read (`git read-tree HEAD`), then a wait
  (a gate run under it), then `git commit` after another session committed lands the old tree on
  the new HEAD; git reports nothing and every check passes. Seen in a project: a session's commit
  un-archived another session's task, dropped its notes and a wiki finding, and was pushed. An undo staged
  on purpose without the worktree names the commit: `STALE_INDEX_OK=<sha> git commit ...`.
- AGENTS.workflow.md (Git): the temp-index commit is one command; nothing between `read-tree`
  and `commit`.

Manual: none.

## v0.18.1

- The OpenCode and Kilo guard plugins are one top-level re-export each of the new
  `.agents/tools/guardPlugin.mjs`, which holds the code. Before, the plugin files held it, and a
  project formatting its `.ts` files (Prettier) failed its gate on them; formatting them by hand
  failed `guard.py --check`. A top-level line comes out the same at any indent width (checked:
  Prettier's defaults, and 4 spaces at width 100); a formatter set to single quotes or no
  semicolons still rewrites it. Verified live again: OpenCode 2.5.1 and Kilo 7.8.40 refuse a
  blocked shell and read call through it.

Manual: `bash .agents/tools/setup.sh` rewrites both plugin files; a formatter exclusion added for
them (`.prettierignore`: `.opencode/plugins/`, `.kilo/plugins/`) can go.

## v0.18.0

- OpenCode (`opencode`) and Kilo (`kilo`) are `agents` choices. Kilo (VS Code extension and CLI)
  is a fork of OpenCode still on OpenCode's 1.x API (its `[v2-port]` is under way); OpenCode 2
  changed config and plugin API, so the two get one shared config file and a guard plugin each:
  - `mcp.py` renders `opencode.json` (both read it; OpenCode 2 migrates the 1.x `mcp` form):
    the servers both get, and `instructions` naming AGENTS.workflow.md, since AGENTS.md's
    `@AGENTS.workflow.md` is Claude Code's import, which neither expands; the file's other keys
    stay. Kilo refuses a project config holding `{env:…}`, so a server with `${env:…}` goes to
    `.opencode/opencode.json` (OpenCode only) and to Kilo's per-user `~/.config/kilo/kilo.json`
    (merged, written only).
  - `guard.py --write` writes `.opencode/plugins/agent-guard.ts` (OpenCode 2's permission
    `evaluate` hook: every permission check, subagents' too, denied with guard.py's reason) and
    `.kilo/plugins/agent-guard.ts` (`tool.execute.before` throws it). Both refuse every call
    when guard.py or python3 is missing. The OpenCode plugin is verified live (OpenCode 2.4.4:
    shell and read blocked, in a subagent too); the Kilo plugin too (Kilo 7.8.40: bash and read
    blocked).
  - `setup.sh` installs OpenCode's newest release binary into `~/.local/bin` and the newest
    `@kilocode/cli`; the devcontainer mounts their data and config from the host's
    `~/.opencode-devcontainer/` and `~/.kilo-devcontainer/`, and recommends the Kilo extension.
  - Skills need nothing: both read `.agents/skills/` (and `.claude/skills/`; the `.agents/` skill
    wins over a Claude stub of the same name).
- The Dockerfile skeleton creates `~/.local/share` and `~/.config` as the user: Docker creates a
  bind-mount target's missing parents root-owned.

Manual (projects adding `opencode` or `kilo`: `copier update --trust --data 'agents=[…]'`):
commit `opencode.json` and the plugins (Kilo's `.kilo/.gitignore`, written on its first start,
ignores itself and its plugin package); drop a
project's own OpenCode mounts or install (the base layer has them now: a second mount of the
same target stops the container); a Dockerfile from before this release (written once, the
project's) needs the `mkdir` of `~/.local/share` and `~/.config` by hand.

## v0.17.3

- The status rename of v0.16.12 (Built to Verify) is a copier migration now:
  `.agents/tools/rename_status.py Built Verify` runs after a `copier update` from before v0.17.3
  (copier runs a migration when from < its version <= to). It renames the status in
  `backlog/config.yml` `statuses` whatever their order (copier never merges config.yml: it is in
  `_skip_if_exists`, so the v0.16.12 step missed it in every project that did not edit it by hand)
  and in the frontmatter of every task and draft file, archived ones included, then renders
  SUMMARY.md. Idempotent: a project that already moved is unchanged, one that missed the step
  (also after v0.16.12) moves now. Before, the CHANGELOG's grep / sed left out
  `backlog/archive/tasks/` and config.yml.
- `copier update` needs `--trust` (migrations, and the `_tasks` entry since v0.17.0 already did);
  the update skill now passes it.

Manual: `python3 backlog/tools/check.py` after the update: each task the migration moved to
Verify names its run (v0.16.13).

## v0.17.2

- Cline in a fresh container now starts with the shared API provider, without its setup screen.
  Cline's extension (4.1.28) does not read `CLINE_PROVIDER_SETTINGS_PATH` itself (its core
  does): it takes URL and key from `~/.cline/data/settings/providers.json`, provider and model
  from `globalState.json`. `cline.py` copies the shared file there when the container has none and
  writes `welcomeViewCompleted`, the plan / act provider and model (LiteLLM; a model already chosen
  stays). Before, the provider had to be entered again in every new container.

## v0.17.1

- Cline's host folders move under `~/.cline/devcontainer/`: `chat/` (was `~/.cline-chat`) and
  `shared/` (was `~/.cline-shared`, the shared `providers.json`), one folder beside Cline's own
  `~/.cline/data` instead of two more in the home folder. Inside the container nothing changes
  (`/home/user/.cline-shared`, `CLINE_PROVIDER_SETTINGS_PATH`).

Manual (agent `cline`), on each host, before the next container start: move `~/.cline-chat` to
`~/.cline/devcontainer/chat` and `~/.cline-shared` to `~/.cline/devcontainer/shared` (Windows:
in `%USERPROFILE%`, Explorer or `move`); then rebuild the container. Without the move the
container starts with an empty chat history and init-host writes a placeholder provider.

## v0.17.0

- The devcontainer is layered and rendered on every update, no longer a skeleton written once.
  copier writes `.devcontainer/base.jsonc` (the template's part, from the answers) on every
  update and `.devcontainer/project.jsonc` (the project's part, with the list `layers`) once.
  The new `.agents/tools/devcontainer.py` merges base, then the layers of vendored layers in the
  order of `layers`, then project.jsonc into `.devcontainer/devcontainer.json` (generated). Maps
  are merged, lists appended, lifecycle commands chained, other values replaced; a `replace` map
  sets keys outright (README, *Devcontainer and toolchain*). copier runs it after copy and
  update (a task); precommit and `check.py` run `--check`; `--project <dir>` renders another
  folder's devcontainer.json on this copy's base (a hub without a copy of its own). Before, a
  template change to the devcontainer never reached a project, and a vendored layer could only
  own the whole file (`own_devcontainer`).

- `cline` is an `agents` choice. The base layer mounts its chat history (`~/.cline-chat`) and
  its API provider (`~/.cline-shared`, `CLINE_PROVIDER_SETTINGS_PATH`: one providers.json for
  every container); `guard.py --write` writes `.clinerules/hooks/PreToolUse` (executable);
  `mcp.py` merges the servers into Cline's per-user MCP file; the new `.agents/tools/cline.py`
  (setup.sh) seeds and reports the shared provider and turns "Enable Hooks" back on. init-host
  writes a placeholder `~/.cline-shared/providers.json` (user-only) when there is none. Before,
  a layer (agentic-eda) had to ship all of it. The Cline extension is now installed only with
  `cline`.

Manual (projects with `devcontainer: true`, or one whose devcontainer.json is the project's
own): copier's update merges the old devcontainer.json into the generated one, often with
conflict markers; what it shows besides the render is the project's own. Move those entries
(mounts, env, commands, extensions, ports) into `.devcontainer/project.jsonc`, delete
devcontainer.json, run `python3 .agents/tools/devcontainer.py` until `--check` passes, then
rebuild the container. A project whose devcontainer comes from a vendored layer: that layer's
CHANGELOG says what replaces the file.

Projects that used Cline without it being an agent: add it (`copier update --trust --data
'agents=[claude-code, cline]'`, the rest of the list as before), then rebuild; without it the
extension leaves `.vscode/extensions.json` / devcontainer.json.

## v0.16.14

- `.wiki/tools/check.py` (no flags): a path git stopped tracking that is still on disk (made
  gitignored, such as a local settings file) no longer counts as removed. Before, every page
  naming `.claude/settings.local.json` was reported once the file left git, though it exists.

Manual: none.

## v0.16.13

- A Verify task names the run that proves it: a `requires:` entry `event: <the run>`
  (`hands: …` where a person runs it) or a dependency on its event task. check.py fails a
  Verify task without one; derive.py leaves the status Verify; SUMMARY.md shows the need. Before,
  what would prove a change sat in the task body or nowhere, so after a recreate nobody could
  list what it was to verify (in infra, 33 of 36 Verify tasks named nothing).

Manual: `python3 backlog/tools/check.py` lists each Verify task without one; read its body and
add the run (`requires:` by hand, *Tasks* in backlog/AGENTS.md), or a dependency on the event
task several share.

## v0.16.12

- Task status Built is now Verify. "Built" read as "the image is built" in projects that build
  images, and it named what is done rather than what is missing; Verify names the next step
  (the live run that proves the change), like the waiting columns name what unblocks a task.

Manual: in `backlog/config.yml` `statuses`, replace `"Built"` with `"Verify"` (copier merges it
unless the project reordered the list), then move the tasks:
`grep -l '^status: Built$' backlog/tasks/*.md | xargs -r sed -i 's/^status: Built$/status: Verify/'`;
`python3 backlog/tools/check.py`.

## v0.16.11

Every instruction file a session loads is read on every turn, so what two of them say is paid
twice (agentic-eda's review of its session start).

- AGENTS.workflow.md, *Docs*: *Where knowledge goes* (design, how-to, a code decision → docs;
  findings → `.wiki/`; a rule → AGENTS.md; a procedure → a skill, read before acting; history →
  git), so the AGENTS.md seed no longer repeats it in every project; *Auto-memory is an inbox*
  points to it. *LLM wiki*: a vendored layer's wiki may be read as files where AGENTS.md says so
  (each MCP server sends its instructions in every session).
- AGENTS.md seed: no "Read AGENTS.workflow.md first" (the import loads it); the gate and install
  script lines without the upstream internals; *Docs* asks only for the project's own kinds of
  knowledge; no *Backlog* section and no *Procedures* line (AGENTS.workflow.md has both).
- backlog/AGENTS.md, *Host contract*: AGENTS.md names the gate, the tracker and its own kinds of
  knowledge; commits follow AGENTS.workflow.md.

Manual: carry `git diff .agents/AGENTS.skeleton.md` into AGENTS.md: delete what
AGENTS.workflow.md now says (the "read first" sentence, the generic *Where knowledge goes*, the
*Backlog* section's work-tracking line, the *Procedures* line, the precommit internals).

## v0.16.10

- Skill copier-agent-workflow-update, new part 4 *Session cost*: compare the first-call tokens
  with the last run's (`sessionCost.py history`), break a grown or never-measured one down,
  and propose to the maintainer what the project never uses to hide (Artifacts, claude.ai
  connectors, skills); the status log notes the tokens. The template ships no such setting:
  what a project can do without, and what an account brings, differ per project. In the
  Sungrow Modbus project, hiding Artifacts, the claude.ai connectors and 13 bundled document
  and browser skills took a headless start from 40.5k to 27.6k tokens.
- Skill copier-agent-workflow-port-method, step 2: ask once which of them the project hides.
- `sessionCost.py overrides`: the `skillOverrides` keys (project, local and user settings)
  that name no skill, exit 1. Claude Code ignores such a key without a word, so a skill a
  release renamed comes back unnoticed. One headless run (Haiku, one turn) with every key
  forced on through `--settings` lists every skill there is; `--listing` reads a saved one.
  The docstring names the three settings and that project settings can only turn them off.

Manual: none. Optional: `python3 .agents/tools/sessionCost.py overrides` if the project
already hides skills.

## v0.16.9

- Keep-alive: a missing auto mode rule is no longer silent. The hook checks the user's
  settings and, without the rule (a new machine or container before `setup.sh`), says the
  CronCreate will be denied; on a denial the agent tells the person in one line (`setup.sh` for
  the next sessions, `/loop` for this one). Skill copier-agent-workflow-update: auto mode may
  deny `setup.sh` (it writes that rule): report it, the maintainer runs it.

Manual: none (beyond v0.16.8's).

## v0.16.8

- Prompt-cache keep-alive for Claude Code (from infra T-339 (Keep-alive auto-mode denial)):
  `.agents/tools/keepAlive.py` as a SessionStart hook (startup, resume) tells the agent to
  create a session cron job answering "waiting for input" every 30 min; `mcp.py` registers the
  hook unless one already runs keepAlive.py. A session idle past the 1 h cache lifetime
  otherwise rewrites its whole context at ~2x input; a ping is a cache read (~0.1x).
- Auto mode's classifier denied the hook's `CronCreate` in 3 of 3 headless sessions (and in a
  VS Code session): the request comes from a hook, not the person. A `permissions.allow`
  entry does not help, and Claude Code ignores `autoMode` in a project's
  `.claude/settings.json` and `settings.local.json` (tested); it reads user, flag and managed
  settings. `setup.sh` therefore runs `keepAlive.py --install`: one rule in
  `~/.claude/settings.json` (`$CLAUDE_CONFIG_DIR`) `autoMode.allow`, after `"$defaults"` so the
  built-in rules stay; an existing list is kept and the rule added or replaced. With it 3 of 3
  were allowed.
- Opt out: `CLAUDE_KEEPALIVE=0` when starting the session; in a session, say it may go idle
  (the agent deletes its job; auto mode allows deleting a job the session created).

Manual: a project with a keep-alive hook of its own deletes it (its script and its
`hooks.SessionStart` entry in `.claude/settings.json`) and repoints its docs to the README's
*Cache keep-alive*; then `setup.sh`.

## v0.16.7

- Skill copier-agent-workflow-update, step 5: stage copier's changes (`git add -A`) and run
  `setup.sh` once more before the gate. A file copier deleted stayed in the index, and a
  project test listing files by `git ls-files` failed on it although the update was fine; and
  `git add` under `core.fileMode=false` dropped the executable bit of the new scripts, so the
  pre-commit hook refused the first commit. A project linter excluding only the older template
  folders fails on `.agents/guards/` (v0.16.0): the step says to exclude it the same way.
- Same skill, step 6: the fast-forward also fails on another session's uncommitted edit to a
  file the commit changes; for `backlog/SUMMARY.md`, save it, check it out, fast-forward and
  regenerate it. Found in the Sungrow Modbus project's update to v0.16.5.
- Skill copier-agent-workflow-review-code, step 2: repetition is its own item (the same thing
  with small variations, here or in another unit, becomes one function or one table; left
  when the copies are expected to diverge), and a test for a fix is one that fails with the
  fix reverted.

Manual: none.

## v0.16.6

A session's fixed context is re-read on every turn, so text that appears twice costs on every
turn (measured in infra T-326 (Session start tokens): 42.3k tokens before the first word).

- AGENTS.workflow.md: open an instruction file with the file-read tool, never `cat`. Claude
  Code attaches a folder's AGENTS.md on the first read there unless that read was the file
  itself; a shell read is invisible to it, so backlog/AGENTS.md (~3.8k tokens) arrived twice
  in a backlog session. The header names every template-owned file and why a project never
  patches them, so no project AGENTS.md needs its own paragraph for it. *LLM wiki* drops the
  tool lists (the permissions hold them) and the note on how the server delivers
  `.wiki/AGENTS.md`.
- `mcp.py` writes `attribution: {commit: "", pr: ""}` into `.claude/settings.json` when the key
  is missing: Claude Code then stops asking every session for the Co-Authored-By line that
  AGENTS.workflow.md forbids (one reminder and one override less in the context). A project's
  own `attribution` stays.
- backlog/AGENTS.md (−1.2k chars): *Porting* moved to the README (agents never port from
  inside a project), the list of the method's skills dropped (the agent's skill listing has
  them), the tools named once.
- AGENTS.md seed: the Code placeholder asks for the project's own REMOVE-WHEN forms only.
- `.agents/tools/sessionCost.py`: what a fresh Claude Code session sends, from the session
  transcripts: first-call usage per session (`history`) and the size of each part of one
  session's first request (`breakdown --skills`), with an A/B recipe for settings.

Manual: run `bash .agents/tools/setup.sh` (it runs `mcp.py`) and commit `.claude/settings.json`.
In the project's AGENTS.md, delete what AGENTS.workflow.md now says: a paragraph on the
template-owned files and why they are not patched, REMOVE-WHEN forms other than the project's
own, "auto-memory is an inbox". Optional: `python3 .agents/tools/sessionCost.py breakdown
<newest transcript> --skills` and hide skills or connectors the project never uses
(`skillOverrides`, `disableClaudeAiConnectors`, `enableArtifact` in `.claude/settings.json`).

## v0.16.5

- setup.sh `ensure_exec_bits`: a file already executable is left alone, and a chmod that fails
  prints one line (`[githooks] cannot set +x on <file> (not its owner?)`) instead of chmod's
  error. A clone written by Git for Windows into a devcontainer bind mount holds root-owned 777
  files: every container start printed seven `chmod: … Operation not permitted` lines although
  the bits were set.

Manual: none.

## v0.16.4

- Skill copier-agent-workflow-update: for the gate in the temporary worktree, link the
  gitignored folders it needs (`node_modules/`, a virtualenv) from the shared tree, and remove
  the links right after the gate. A fresh worktree has none of them, so in a project with npm
  checks the gate failed on tsc although the update was fine. A `dir/` ignore pattern does not
  match a symlink, so a link left in place is untracked: a commit could take it and `git
  worktree remove` refuses. Step 2 keeps the shared tree's path in `$S`.

Manual: none.

## v0.16.3

- `check.py`: the task-reference check reads dot folders in the worktree too (`doc/<x>/.wiki/`),
  as the staged run does from the index: the gate passed and the pre-commit hook failed on the
  same reference (found in a project with a second wiki in `doc/<device>/.wiki/`).
- `check.py` fails a task id two open tasks share or an archived task holds. Only `backlog
  doctor` found them, and check.py skips it where the Backlog.md CLI does not run.
- backlog/AGENTS.md: where the CLI does not run (its glibc binary on musl), task metadata is
  edited by hand, a new task takes the next free id, one session at a time; derive.py and
  check.py after it. The rule allowed only the CLI, which such a host cannot run.
- Skill copier-agent-workflow-update: the worktree commands are chained with `&&` and the
  worktree is checked before `copier update`. With `;`, a failed `git worktree add` let copier
  run in the shared worktree.

Manual: none. A project with old bare task references in a dot folder under its docs now sees
them in the gate too: fix them (`T-### (brief)`).

## v0.16.2

- A part of an epic keeps an id of its own: backlog/AGENTS.md said to create one with
  `backlog task create -p T-###`, but Backlog.md then mints a sub-id (`T-###.01`, file
  `t-###.01 - …`), which check.py fails as an id that does not match its filename. The rule
  now says to create the part without `-p` and add `parent_task_id:` to its frontmatter, and
  names the two fields the CLI cannot set (`requires:`, `parent_task_id:`). check.py names a
  sub-id as such, with the fix.

Manual:
- A task created with `-p` (file `t-###.NN - …`): create it again without `-p`, add
  `parent_task_id:`, delete the sub-id file.

## v0.16.1

- `prepush.sh` checks out the submodules of the pushed tip in its temporary worktree before the
  checks. Without them a layer vendored as a submodule was an empty folder there, check.py read
  the stubs of its `skill_dirs` skills as entries of skills that no longer exist, and every push
  of such a project was refused although the gate passed in the real tree. A submodule pointer
  that is not on its server now fails the push: push the submodule first.
- `check.py`: the REMOVE-WHEN scan never enters a submodule, also under `submodule.recurse=true`
  (`git grep` entered it, `own_backlogs()` lists a submodule only as its gitlink): a vendored
  layer's own marker forms failed as unknown. A submodule is a repo with its own checks.

Manual:
- A project that listed a vendored layer's marker form in `remove_when_forms` only because of
  the scan drops that entry.

## v0.16.0

- Agent guard: `.agents/tools/guard.py` is the pre-tool hook of every agent. It tells the agent by
  its payload (Claude Code; Copilot in VS Code and its CLI, which read `.claude/settings.json`;
  VS Code's Claude harness; Codex; Cursor; Cline), runs the guard modules and answers in the
  agent's form (exit 2, Cline's `{"cancel"}`, Cursor's `{"permission"}`). A module that fails, a
  missing script or a missing python3 blocks the call. `guard.py --write` (setup.sh) registers it
  per `agents`: `hooks.PreToolUse` in `.claude/settings.json`, `.codex/hooks.json`,
  `.cursor/hooks.json`, changing only its own entry; `--check` (precommit, check.py) fails a
  missing registration; `--selftest` runs the parser and each module's `CASES`.
- Guard modules: `.agents/guards/*.py` (upstream's and the project's) and `<layer>/.agents/guards/`
  of a vendored layer. Upstream ships `git_bypass.py`: blocks `--no-verify`, `git commit -n`,
  `commit-tree`, `update-ref`, `git -c core.hooksPath=…` and changing core.hooksPath; commit
  messages and heredocs are not read as commands. AGENTS.workflow.md *Git* names the guard and
  the pre-push hook; an editor's commit button that skips hooks is no way to commit.
- `.githooks/pre-push` (written once, then the project's) calls `.agents/tools/prepush.sh`:
  `precommit.sh --all` on each pushed tip in a temporary worktree. Catches commits made around
  the pre-commit hook (VS Code's Agents window commits with `--no-verify`); skips with a warning
  without python3, as precommit.sh does.

Manual:
- `bash .agents/tools/setup.sh`: registers the guard and sets the executable bits of the new
  files; commit `.claude/settings.json` (and `.codex/hooks.json`, `.cursor/hooks.json`).
- A project that already ran a pre-tool hook of its own keeps it: guard.py adds its entry first
  and leaves the others. A rule that fits a guard module can move into `.agents/guards/`.

## v0.15.0

- A waiting task's status says what unblocks it, one board column each, instead of one Blocked
  for every reason: Decision (milestone Decision), On-demand (a need that may never come), Go
  (the maintainer's OK or a time slot), Dependency (an open task), Upstream-release, Event
  (something in the running system), Hands (a person, hardware, an account). A task with
  several takes the first in that order (`WAITING` in `backlog_files.py`). In a project most
  of a hundred Blocked tasks waited on the maintainer, and the board did not show it.
- `requires:` entries start with their kind (`go:`, `upstream-release:`, `event:`, `hands:`,
  `on-demand:`), which names the status; check.py fails an entry without one, derive.py leaves
  its task as it is and exits 1. check.py also fails a `statuses` list lacking a derived status.
- SUMMARY.md: a count per waiting status at the top and a *Waiting* section listing what each
  task waits on (Decision has its milestone's section). `next.py --waiting <status>` lists one
  column with its reasons.
- Milestone Blocker is gone: the status now says why a task waits, so Blocker and Future
  differed only in name. Skill copier-agent-workflow-backlog-housekeeping checks each waiting
  status against its reasons.

Manual:
- `backlog/config.yml` (copier writes it once): in `statuses` replace `"Blocked"` with
  `"Decision", "Go", "Hands", "Dependency", "Upstream-release", "Event", "On-demand"` (the
  board's column order; keep the rest).
- Prefix every `requires:` entry (open tasks, Recurring triggers included: `event:`) with its
  kind; `python3 backlog/tools/check.py` names each one left.
- Milestone Blocker: move its tasks to Future or Next (`backlog task edit <id> -m Future`); a
  task there whose wait sat only in its description ("At the next …") gets a `requires:`
  entry; then delete `backlog/milestones/m-2 - blocker.md` (milestones are the project's) and
  fix links to it.
- `python3 backlog/tools/derive.py`, `summary.py`, `check.py`.

## v0.14.0

- `check.py`: the REMOVE-WHEN check leaves out every folder below the root with a backlog of its
  own (`*/backlog/config.yml` in git): a vendored layer (a subtree of another repo using the
  method) and a nested copy. Their markers name their own tasks and forms: checked against the
  root's backlog, a layer's `REMOVE-WHEN(T-012)` passed or failed on an unrelated task of the
  same id, and its own forms failed as unknown in every project carrying it. A nested copy's
  markers are checked by its own check.py, a vendored layer's in its own repo. The exclusion of
  `nested_copies` meant to do this for nested copies never ran (it sat in a comment).

Manual: none. A `remove_when_forms` entry added only for a vendored layer's forms can go.

## v0.13.0

- Skill `copier-agent-workflow-playwright`: driving a web app in a headless browser (own npm
  package with a pinned Playwright, chromium and its system libraries, exploring with
  screenshots, the probe and its wrapper, credentials, traps of forms and canvas apps).
- Devcontainer skeleton: chromium's system libraries, from Playwright's own list for the image's
  Debian release (`npx -y playwright@latest install-deps chromium`), never a hand-kept one.
  `playwright install chromium` succeeds without them and the browser then dies at launch
  (found in a project whose own devcontainer listed four of them by hand and lacked libgbm1).
  CI builds the image and launches chromium in it.

Manual:
- A devcontainer of the project's own (`own_devcontainer`), or a skeleton written before this
  version (copier writes it once): add as root after the apt packages
  `RUN npx -y playwright@latest install-deps chromium && rm -rf /var/lib/apt/lists/* /root/.npm`
  (a Debian or Ubuntu base Playwright supports), and drop hand-listed browser libraries.
- A browser skill of the project's own: keep its project specifics and point to this one for the
  basics.

## v0.12.0

- `check.py` (worktree and staged) enforces the `REMOVE-WHEN` markers in tracked files that are
  not markdown: `REMOVE-WHEN(T-###)` fails once the task is not open (the marked code goes in
  the commit that archives it); a fix outside the repo (`REMOVE-WHEN(<what ends it>,
  <owner>/<repo>#<n>)`) passes, watched by the file's owner; any other form fails unless
  `remove_when_forms` in `backlog/config.yml` lists a prefix of its content (`"k3s>"`): those
  are the project's own, enforced by a check of its own. The rule was upstream, the
  enforcement only in projects that wrote a checker: elsewhere a marker was a comment again.
  Nested copies check their own markers; every `backlog/tools/check.py` (it spells out the
  forms) is skipped.

Manual:
- `backlog/config.yml`: `remove_when_forms: [...]` with the prefixes of the project's own forms
  (copier adds `remove_when_forms: []`).
- A project checker of its own: keep only the project's forms; the task form and the unknown-form
  check are check.py's now.
- Code that spells a form out (a checker's docstring, a usage text): word it so it does not read
  as a marker (`REMOVE-WHEN with k3s>…`), or check.py fails on it.

## v0.11.0

- The marker for code correct only for a while is `REMOVE-WHEN(<the event that ends it>)`
  (was `ONE-SHOT(...)`): it says what to do and when, for a migration as for a workaround that
  lasts months, where "one-shot" fit only the run-once migration. Forms: `REMOVE-WHEN(T-###)`
  (backlog/AGENTS.md), a fix outside the repo `REMOVE-WHEN(<what ends it>, <owner>/<repo>#<n>)`
  (AGENTS.workflow.md, `backlog/tools/stubs.py`), the project's own in AGENTS.md.

Manual:
- Rename every `ONE-SHOT(` marker in the project to `REMOVE-WHEN(`, and a trigger written as
  the state the code is correct in to the event that ends it (`k3s<=v1.2.3` →
  `k3s>v1.2.3`); the project's marker checker and AGENTS.md's forms line follow.

## v0.10.0

Found running a dozen agents in parallel on one shared worktree:
- AGENTS.workflow.md *Git*: the temp-index recipe takes its message from a file of its own
  (`MSG=$(mktemp)`, `git commit -F "$MSG"`); git reads the message only after the hook, so two
  agents sharing one file name committed each other's message. `cannot lock ref 'HEAD'`:
  retry until it lands (with a hook of minutes, losing eight times in a row happened), and
  never commit around the hook (`commit-tree`, `update-ref`, `--no-verify`): that content lands
  unchecked, and the shared index keeps blobs a later commit reverts to.
- AGENTS.workflow.md *Code*: a fix outside the repo has a ONE-SHOT form of its own,
  `ONE-SHOT(<what ends it>, <owner>/<repo>#<n>)` (as in `backlog/tools/stubs.py`), so a
  project's marker checker can accept it instead of failing or ignoring free text.
- `.agents/tools/precommit.sh --all`: the method's checks over the worktree for a project's
  gate (renders `backlog/SUMMARY.md` from the worktree, nested copies' too, then `check.py`).
  A gate calling it gets upstream's new checks with `copier update`, where a copied tool list
  drifts; it also ends the gate's standing "SUMMARY.md differs from its render" while other
  sessions have task edits in the worktree. Any other argument exits 2.
- `check.py`: task references without their brief are found in AGENTS.md and
  `.agents/skills/` too (worktree and staged), not only in backlog/ and the docs.
- `check.py`: the v0.5.0 check for a milestone titled Recurrent is gone.

Manual:
- Gate: replace `python3 backlog/tools/check.py` (or a copy of the precommit tool list) with
  `bash .agents/tools/precommit.sh --all`, and say so in AGENTS.md's Gate line.
- Fix the bare task references the wider check now reports in AGENTS.md and the skills
  (`T-### (brief)`).
- A project's ONE-SHOT checker: accept the form `ONE-SHOT(<what ends it>, <owner>/<repo>#<n>)`.
- A project updating from before v0.5.0: rename milestone Recurrent to Recurring by hand
  (v0.5.0's manual step); nothing checks it any more.

## v0.9.2

- `setup.sh` exits 1 when a tool is still not installed at the end of the run (download or build
  failed, npm or uv missing, offline with none installed) and names those tools; a failed update
  of an installed tool still only warns. A project's install script or devcontainer command saw
  exit 0 before and went on without the agent toolchain (found in a project where a DNS blip at
  container start left `~/.local/bin` empty and the llmwiki MCP server failed to start).

Manual: none. A caller that chains on `setup.sh` (`&&`, `set -e`) now stops there while a tool
is missing: intended.

## v0.9.1

- Root `.gitattributes` (`* text=auto eol=lf`, written once): every text file LF, also in a
  Windows checkout under `core.autocrlf=true`. Only the tool folders and `backlog/` had LF
  rules; the other files came out CRLF there and showed as modified in the container.

Manual:
- A project with a root `.gitattributes` of its own (copier skips the file): add
  `* text=auto eol=lf` to it by hand.
- In the update commit: `git add --renormalize .` (stages files committed with CRLF as LF).

## v0.9.0

- Editor extensions (skeleton `devcontainer.json`, or `.vscode/extensions.json` without a
  devcontainer) add `mhutchie.git-graph` (Git Graph: the sessions' commits on the shared
  worktree, before a push), `bierner.markdown-mermaid` (Mermaid diagrams in the docs and the
  wiki, in the preview) and `saoudrizwan.claude-dev` (Cline).

Manual:
- Both files are written once: add the three ids by hand to
  `customizations.vscode.extensions` in `.devcontainer/devcontainer.json`, to
  `recommendations` in `.vscode/extensions.json`, or (`own_devcontainer`) to the project's
  own devcontainer.

## v0.8.5

Windows hosts (found adopting the method in a clean project on Windows):
- `precommit.sh`: without a working `python3` (a Windows host committing outside the container,
  TortoiseGit, the Store alias) the hook skips the checks with a warning instead of failing every
  commit; `core.hooksPath` is repo config the container shares with the host.
- `summary.py`: links in `backlog/SUMMARY.md` use `/` also when rendered on Windows (were
  `tasks\t-001...`, broken on GitLab / GitHub and Linux).
- `.wiki/tools/.gitattributes` (LF), like `.agents/tools/` and `.githooks/`; the template repository
  has a `.gitattributes` of its own, so copier's clone stays LF under `core.autocrlf=true`.
- README: run `setup.sh` before the first commit on Windows (`core.fileMode=false` drops the exec
  bits), and Windows folders on a Git Bash `PATH` as `/c/...`, never `C:/...`.

Manual: none (a `SUMMARY.md` rendered on Windows heals on the next commit).

## v0.8.4

- `.wiki/tools/check.py --staged`: a staged change of line endings alone no longer warns ("changed and
  no .wiki page is staged", "summary not staged"). A CRLF / LF renormalization commit (e.g. after
  `* text=auto` in `.gitattributes`) stages hundreds of files and printed a warning for each one a wiki
  page names.

Manual: none.

## v0.8.3

- Skeleton `devcontainer.json`: `postAttachCommand` also drops UNC `safe.directory` entries
  (`%(prefix)//server/share/...`, Git for Windows on a network share); v0.8.0 dropped only
  drive-letter paths.

Manual:
- Projects with the skeleton: take the new `postAttachCommand` into `.devcontainer/devcontainer.json`
  by hand (copier never rewrites it).

## v0.8.2

- `precommit.sh` unsets `GIT_DIR` / `GIT_WORK_TREE`: git exports `GIT_DIR` to hooks in a linked
  worktree (the update skill commits from one), and with it set a nested copy's staged checks
  read the root's `backlog/config.yml` and failed (skill stubs "no longer exist", the nested
  copy "holds no copy of the method").

Manual: none.

## v0.8.1

- `stubs.py` / `check.py`: the `copier-agent-workflow-*` skills of a `skill_dirs` layer are no
  longer exposed. A layer on the method (e.g. a shared submodule) runs its own copy at its own
  version; when the project's copy renamed or dropped a skill (v0.7.0's merge into
  copier-agent-workflow-update), the layer's old skill came back as a stub.

Manual:
- `bash .agents/tools/setup.sh`, then `python3 backlog/tools/check.py`: it names the stubs of
  layer method skills that are now stale; delete those `.agents/skills/<name>/` and
  `.claude/skills/<name>/`.

## v0.8.0

- The devcontainer skeleton's image is the official `python` image (Debian trixie) at the new
  answer `python_version` (default: the newest stable, 3.15), with Node.js at `node_version`
  (default: the newest LTS, 26) copied from the official `node` image; until now Debian's
  system Python (3.11) and Node 22 on bookworm. CI builds the image and runs `setup.sh` in it.
- Skeleton `devcontainer.json`: `GH_CONFIG_DIR` keeps the container's `gh auth login` in the
  Claude mount; `postAttachCommand` drops the `safe.directory` entries a Windows host's
  `~/.gitconfig` brings in.
- New answer `own_devcontainer` (with `devcontainer=false`): the project has a devcontainer of
  its own, so no `.vscode/extensions.json` is written beside it.

Manual:
- Projects with the skeleton (`devcontainer=true`): copier never rewrites `.devcontainer/`;
  take the new `Dockerfile` (render it into an empty folder with `copier copy --defaults
  --data project_name=x --data devcontainer=true --data python_version=<yours>`) and the two
  `devcontainer.json` entries by hand, then *Rebuild Container*.
  Pin `python_version` (`copier update --data python_version=3.x`) where the stack needs
  another Python. Debian packages renamed in trixie (`*t64`, e.g. `libpcap0.8t64`) need their
  new names in your apt lists.
- Projects with a devcontainer of their own: `copier update --data own_devcontainer=true`.
  copier then deletes the `.vscode/extensions.json` v0.7.2 wrote, also an edited one (the
  template no longer renders it): keep it with `git checkout HEAD -- .vscode/extensions.json`
  before committing. Add `GH_CONFIG_DIR` and the `postAttachCommand` if you like them.
- AGENTS.workflow.md, *Git*: staging HEAD's copy of a shared file keeps the file's mode
  (`git ls-files -s`); the fixed `100644` dropped the executable bit of a hook or script.

## v0.7.2

- Without a devcontainer, `.vscode/extensions.json` (written once, then the project's) recommends
  the agents' VS Code extensions and the Backlog.md board (`ysamlan.vscode-backlog-md`), which
  until now only the devcontainer installed. Both take the list from the computed copier value
  `vscode_extensions`.

Manual:
- A project that already has `.vscode/extensions.json`: copier keeps it; add
  `ysamlan.vscode-backlog-md` (and the agents' extensions) to its `recommendations` by hand.
- Install the recommended extensions (VS Code: *Extensions: Show Recommended Extensions*).

## v0.7.1

From v0.6.0, update straight to v0.7.1 and do v0.7.0's manual steps too.

- `setup.sh` stages the executable bit alone (`update-index --cacheinfo` on the blob the index
  holds). v0.6.0's `update-index --chmod=+x` also staged the file's unstaged edits: in a shared
  worktree, another session's, into whatever commit came next. `check.py`'s finding points to
  `setup.sh` instead of that command.
- `setup.sh`: a Backlog.md CLI installed other than by global npm is no longer reinstalled on
  every run (its version falls back to `backlog --version`).
- copier-agent-workflow-update, step 3: copier may stage mode changes either way (100644 →
  100755 where a project recorded the scripts without the bit); `git reset -q`, and step 5's
  `setup.sh` stages what the files need.

Manual: none beyond v0.7.0's.

## v0.7.0

- One update skill: copier-agent-workflow-method-update and copier-agent-workflow-tool-updates
  merge into **copier-agent-workflow-update** (template part first, then the tools). New in
  the tool part: each installed tool must run on this host (`<tool> --version` exits 0), not
  only be the newest release.
- `check.py`: a Backlog.md CLI that is installed but does not execute (its glibc binary on
  musl/Alpine) skips `backlog doctor` with a note instead of a finding.
- `setup.sh`: Backlog.md's installed version comes from its npm package, so a binary that does
  not run is no longer reinstalled on every run; a warning says when it does not run.
- README: pitfall for Alpine/musl hosts (PATH for non-interactive shells, Backlog.md).

Manual:
- copier removes the two old skills and their `.claude/skills/` stubs; `setup.sh` writes the
  new stub.
- The Recurring task that named copier-agent-workflow-tool-updates now names
  copier-agent-workflow-update (create it if there is none); AGENTS.md and project skills that
  name either old skill (`git grep -n 'method-update\|tool-updates'`) name the new one.

## v0.6.0

- Nested copies: `nested_copies: [<dir>, …]` in `backlog/config.yml` lists folders that carry a
  copy of the method of their own (a board revision in a monorepo, a vendored layer on the
  method). `precommit.sh` runs each one's `precommit.sh`; `check.py` checks the entries and, in
  worktree mode, runs each one's `check.py`; `mcp.py` gives each nested wiki the server
  `llmwiki-<folder name>` (read-only tools as `llmwiki`; a source server of that name wins);
  `.wiki/tools/check.py --staged` ignores files below a nested copy. A copy that is itself
  nested (git prefix not empty) renders no agent files: `mcp.py` does nothing there.
- Executable bits: with `core.fileMode=false` (Windows checkouts) `git add` drops the bit and git
  skips `.githooks/pre-commit` silently. `setup.sh` sets it on disk and in the index
  (`.githooks/pre-commit`, `.agents/tools/setup.sh`, `mcp.py`, `init-host.sh`); `check.py`
  fails on a file recorded 100644.
- copier-agent-workflow-port-method: step 0 (vendored layers first, temporary worktree under
  `~/`, submodules); nested copies in step 2; the exec bit in step 3; step 5 migrates an
  existing wiki in another format (and splits it for a nested copy) instead of `wiki_init`.
- copier-agent-workflow-method-update: unstage copier's mode resets; `submodule.recurse` and
  worktrees holding submodules; nested copies are updated with the root.

Manual:
- `backlog/config.yml` (never overwritten): add `nested_copies: []`, or the list of nested
  copies. With nested copies: drop hand-made wiring the tools now do (the nested
  `precommit.sh` call in `.githooks/pre-commit`, a hand-written nested `llmwiki` server in
  `.agents/mcp.json`, the nested copy's rendered `.mcp.json`, `.claude/settings.json`,
  `.cursor/mcp.json`, `.codex/config.toml`), run `python3 .agents/tools/mcp.py`, and
  `copier update` each nested copy too.
- `bash .agents/tools/setup.sh` (sets the executable bits); commit what it stages.

## v0.5.5

- Status `Recurring`: `derive.py` sets it on exactly the tasks of milestone Recurring (and
  re-derives Blocked/Ready for a task moved out of it); `check.py` holds it there and fails
  when `config.yml`'s `statuses` lacks it. A recurring task is never Ready, WIP or Done, so
  the board shows it in a column of its own instead of among the work that can finish; a run
  claims it by `assignee` only. `next.py` lists as due the Recurring tasks whose `due_date`
  has passed and that nothing blocks (also with `--actor`).

Manual:
- `backlog/config.yml` (never overwritten): add `"Recurring"` to `statuses`, then
  `python3 backlog/tools/derive.py` (its recurring tasks move from Ready/Blocked to Recurring).

## v0.5.4

- `setup.sh`: every tool at its newest release on every run, not only copier and Backlog.md:
  uv and gh (GitHub's latest release), llmwiki (newest `v*` tag, rebuilt beside the old build),
  claude (`claude update`), codex (npm); offline, the installed one stays. A warning when
  `~/.local/bin` is not on the caller's PATH or another copy shadows a tool it installed (an
  older install script's `/usr/local/bin` links, a devcontainer without the PATH).
- `mcp.py` keeps the indent of `.claude/settings.json` (it rewrote a 4-space file with 2).
- `init-host.ps1` / `init-host.sh` warn on a `source=${localEnv:...}` mount in another form
  than `${localEnv:HOME}${localEnv:USERPROFILE}/...`: they create no folder for it.
- copier-agent-workflow-method-update: what to do when the fast-forward fails (another session
  committed during the update); `wiki_lint` only after the fast-forward (the MCP server reads
  the shared tree).

Manual:
- `bash .agents/tools/setup.sh`; fix what its `[path]` warnings name.

## v0.5.3

- `setup.sh` pins nothing: copier and Backlog.md are installed at their newest release, looked
  up on every run (PyPI, npm); offline, the installed one stays. The two-week cooldown and the
  pins are gone (`COPIER_VERSION`, `BACKLOG_MD_VERSION`); CI installs the newest too, so a
  breaking release shows there first. copier-agent-workflow-tool-updates reviews what a new
  release changed instead of moving pins.
- Pre-commit: the method's checks live in `.agents/tools/precommit.sh` (upstream-owned); the
  shipped `.githooks/pre-commit` only calls it and is written once (`_skip_if_exists`), then
  the project's. A project hook calls the script instead of copying its lines, so a new check
  arrives with `copier update` and the hook no longer conflicts.

Manual:
- `.githooks/pre-commit`: still the shipped v0.4.0–v0.5.2 hook (four python3 lines): replace
  its body with `bash .agents/tools/precommit.sh` (copier no longer writes it). A hook of the
  project's own: replace the method's lines (`summary.py --staged`, `check.py --staged`, the
  wiki check, `mcp.py --check`) with `bash .agents/tools/precommit.sh`.
- AGENTS.md: a line naming the method's pins or the hook's four checks: say newest releases,
  and that the hook calls `.agents/tools/precommit.sh` (`git diff .agents/AGENTS.skeleton.md`).
- `bash .agents/tools/setup.sh`: moves copier and Backlog.md to their newest release.

## v0.5.2

- Devcontainer skeleton: `initializeCommand` runs `.agents/tools/init-host.ps1` (Windows,
  `powershell`) or else `.agents/tools/init-host.sh`; both create every
  `source=${localEnv:HOME}${localEnv:USERPROFILE}/...` folder of `mounts`. The former
  `mkdir "..." || cd .` never worked on Windows: the devcontainer CLI passes the string to
  `cmd.exe /c` with `"` escaped as `\"`, every mkdir failed ("syntax incorrect"), `|| cd .` hid
  it, and a start without an existing agent home failed on the missing bind source.
- README: the assisted devcontainer setup leads the feature list; the pre-commit item is gone.

Manual:
- Skeleton or a devcontainer of the project's own (never overwritten): replace
  `initializeCommand` with
  `"powershell -NoProfile -ExecutionPolicy Bypass -File .agents/tools/init-host.ps1 || sh .agents/tools/init-host.sh"`.

## v0.5.1

- `mcp.py`: values from the environment are written `${env:NAME}` in `.agents/mcp.json` and
  rendered per agent: Claude Code `${NAME}`, Cursor `${env:NAME}`, Codex
  `bearer_token_env_var` (an `Authorization: Bearer ${env:NAME}` header), `env_http_headers`
  (a header that is exactly `${env:NAME}`), `env_vars` (an `env` entry `NAME = "${env:NAME}"`).
  Before, headers and env went to every agent verbatim, so Codex and Cursor sent the literal
  text. A form an agent cannot express, or a bare `${NAME}` in the source, is an error.
- Devcontainer skeleton: `"waitFor": "postStartCommand"`, so VS Code and the agents start
  after `setup.sh` (an agent started earlier found no MCP binaries after a rebuild).

Manual:
- `.agents/mcp.json`: write environment references as `${env:NAME}` (a bare `${NAME}` is an
  error now); then `python3 .agents/tools/mcp.py` and commit the rendered files.
- A devcontainer of the project's own (the skeleton is never overwritten): add
  `"waitFor": "postStartCommand"`.

## v0.5.0

- Skills in one home: backlog-housekeeping and close-session move from `backlog/skills/` to
  `.agents/skills/` (Codex and Cursor read it natively). Claude Code reads only
  `.claude/skills/`: `stubs.py` writes one entry per skill there, a stub or (question
  `claude_skill_links: symlink`; the template then ships no `.claude/`) a relative directory
  symlink; `check.py` accepts both, reports an entry whose skill is gone and a real skill only
  Claude Code sees; `stubs.py` never overwrites a real skill. ONE-SHOT until Claude Code reads
  `.agents/skills/` (anthropics/claude-code#31005; the skill
  copier-agent-workflow-tool-updates watches it).
- "Recurring" (was "Recurrent"): milestone m-5 title and file, label `recurring` that
  `derive.py` sets on exactly its tasks (`check.py` checks it), `backlog/recurring/` for the
  recurring skills' project data (`review-code.md`, `review-docs.md`). `check.py` also fails
  on a milestone id defined twice; broken milestone files are findings, not tracebacks.
- `.agents/tools/setup.sh` (upstream-owned): installs and wires the agent toolchain: copier and
  Backlog.md pinned; uv, gh, llmwiki and the CLIs of the chosen agents at their newest release
  once; `core.hooksPath` (not in a nested copy); skill entries; MCP files. Puts
  `~/.local/bin` on PATH, builds llmwiki beside the old build, exit code 1 when stubs.py or
  mcp.py fail. A project calls it from its install script or devcontainer.
- `.agents/mcp.json` (project-owned) + `.agents/tools/mcp.py`: one list of MCP servers
  (`readOnlyTools`, `agents` per server) rendered to `.mcp.json` + Claude's
  `permissions.allow` (only adds), `.cursor/mcp.json`, and dotted keys at the top of
  `.codex/config.toml`. `mcp.py --check` in the pre-commit hook and `check.py`.
- Questions `agents` (claude-code, codex, cursor), `devcontainer` (optional skeleton:
  Dockerfile + devcontainer.json mounting the agents' homes, `CLAUDE_CONFIG_DIR` for
  claude-code, calling `setup.sh`; written once), `claude_skill_links`.
  `_min_copier_version` 9.8.0 (list answers to `multiselect` with `--data`).
- `--staged` mode: NUL-separated paths (non-ASCII task names), gitlinks skipped, staged
  symlinks by their mode. Frontmatter: column-0 list items, a BOM, a scalar `requires:`.
- `.gitattributes` in `.agents/tools/` and `.githooks/` (LF); `backlog/tools/.gitignore`; the
  wiki check ignores the rendered MCP files and `.githooks/`.
- Docs: README *Devcontainer and toolchain* (three ways to run setup.sh, prerequisites,
  pitfalls); method-update and the Update prompt run `setup.sh` and carry skeleton changes
  into AGENTS.md; skill descriptions; CI uses the Backlog.md pin of setup.sh.

Manual:
- Answers: `copier update --defaults` gives `agents=[claude-code]`; a project with Codex or
  Cursor passes `--data 'agents=[claude-code, codex]'` once.
- `backlog/config.yml` (never overwritten): add `"recurring"` to `labels`, and
  `claude_skill_links: "stub"`.
- Milestones are never overwritten: if `m-5 - recurrent.md` is still there (a project that
  edited it), move its description to `m-5 - recurring.md` and delete it; title "Recurring".
- `git mv backlog/docs/review-code.md backlog/docs/review-docs.md backlog/recurring/`.
- MCP: move the servers of `.mcp.json` into `.agents/mcp.json` (read-only tools of
  `.claude/settings.json` as `readOnlyTools`); the default `llmwiki` entry there: replace it if
  the project registered llmwiki under another name or command.
- Install script / devcontainer: call `bash .agents/tools/setup.sh` and drop the functions it
  replaces (an install script that installs copier or Backlog.md itself, too); then run it and
  commit the rendered MCP files.
- `python3 backlog/tools/derive.py` (labels).
- `git diff .agents/AGENTS.skeleton.md`: carry the skeleton's changes into AGENTS.md.
- `git grep -ni 'backlog/skills/\|backlog/docs/review-\|recurrent'` and fix each reference.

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
