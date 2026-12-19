# copier-agent-workflow

A working method for coding agents (Claude Code, Codex, Cursor, Cline, OpenCode, Kilo), as a
[copier](https://copier.readthedocs.io) template:

- **Assisted devcontainer setup**: answer `devcontainer=true` and *Reopen in Container* gives
  a ready agent workspace. The agents' homes (logins, settings, memory) are mounted from the
  host, and on every start `.agents/tools/setup.sh` installs the agent CLIs, Backlog.md and
  llmwiki, then wires each agent's skills and MCP servers. A vendored layer and the project add
  their parts as layers, merged into devcontainer.json. Without a container, the same
  script sets up the machine. Details: [Devcontainer and toolchain](#devcontainer-and-toolchain).
- **AGENTS.workflow.md**: portable rules (style, git in a shared worktree or Subversion, docs, verifying),
  never edited in a project: a change goes upstream.
- **backlog/**: a [Backlog.md](https://github.com/MrLesk/Backlog.md) backlog with its own
  rules, a generated index (`SUMMARY.md`, opening with what an agent can start and what waits
  on the maintainer, by priority), a validator, Kanban columns that say what a waiting
  task waits on (a decision, a dependency, an upstream release, a person's hands …),
  who-can-do-it labels, dependency counters, epics and events, recurring tasks.
- **.wiki/tools/**: keeps an [LLM wiki](https://github.com/microsoft/llmwiki) (the agents'
  knowledge store) in step with docs and code.
- **Skills** (Agent Skills format in `.agents/skills/`, entries for Claude Code in
  `.claude/skills/`): backlog housekeeping, saving and closing a session, recurring code and doc reviews,
  memory sweep, wiki cleanup, porting a project, updating the method and its tools, bringing
  a project back to mainline (every answer asked again, every local divergence reviewed),
  uploading a project's change into the template, browser
  checks with Playwright (whose system libraries the template's Dockerfile carries).
- **One MCP list**: `.agents/mcp.json`; `.agents/tools/mcp.py` renders every agent's MCP
  file from it.
- **One agent guard**: `.agents/tools/guard.py` is the pre-tool hook of every agent (Claude Code,
  Copilot and VS Code's Claude harness through `.claude/settings.json`, Codex, Cursor, Cline
  through `.clinerules/hooks/PreToolUse`, OpenCode and Kilo through a plugin of each, a one-line
  re-export of `.agents/tools/guardPlugin.mjs` that a formatter leaves alone); it reads each
  agent's payload and answers in its form. Any tool with a command argument counts as a shell (Monitor,
  PowerShell, a new CLI tool), and every string argument of an MCP call counts as a path.
  Rules are guard modules in `.agents/guards/` (and `<layer>/.agents/guards/` of a vendored layer);
  the method ships `git_bypass.py`: no commit around the hooks. `.githooks/pre-push` checks each
  pushed tip in a temporary worktree. A project in Subversion gets `svn_safe.py` instead
  ([SVN projects](#svn-projects)).
- **Parallel sessions in one worktree** (git): `.agents/tools/commit.py` commits only the named
  paths, from a temp index built under the repository's commit lock, so sessions commit in turn
  instead of racing (a lost `HEAD` lock, a stale index undoing another commit); `--append` adds
  a log line once, `--blob` commits a file holding another session's edits as HEAD's copy plus
  yours. The pre-commit hook runs its read-only checks side by side, so it costs the slowest
  check, not the sum.
- **Context cost**: `.agents/tools/sessionCost.py` shows what a fresh Claude Code session sends
  before any work (per session, and per part of one session's first request), and checks that
  each `skillOverrides` key still names a skill; the update skill proposes what to hide.
- **Migrations**: a rename of something a project owns (a task status in its task files and
  `backlog/config.yml`) runs on the `copier update` that crosses the release, through copier's
  `_migrations` (`--trust`), e.g. `.agents/tools/rename_status.py <old> <new>`; a label renamed
  by changing an answer moves with `.agents/tools/rename_label.py <old> <new>`.
- **Cache keep-alive** (Claude Code): `.agents/tools/keepAlive.py`, a SessionStart hook
  `mcp.py` registers, has each session create a cron job that pings every 30 min while it idles:
  the prompt cache (1 h) stays warm, a break of 1 h to ~5 h costs a few cache reads instead of
  one full rewrite. Auto mode denies a job a hook asked for, and Claude Code takes `autoMode`
  rules only from user settings: `setup.sh` adds one to `~/.claude/settings.json`
  (`keepAlive.py --install`, after `"$defaults"`). The job fires only while the session waits
  for the person, so a ping after work also saves the session (skill
  copier-agent-workflow-save-session: status logs of the tasks worked on, findings into the
  wiki; no gate, no commit, the files stay in the worktree) and names them: "<date time>: ah ah
  ah ah, stayin’ alive; saved T-012 (Guard quoting); wiki: guard-quoting"; with nothing new
  since the last save: "…; nothing to save", at the plain ping's cost. In a permission
  mode that asks, a save waits on its first prompt and the pings stop until it is answered.
  Opt out with `CLAUDE_KEEPALIVE=0` at start (`CLAUDE_KEEPALIVE=ping`: pings, never saves); in
  a session, skill copier-agent-workflow-keep-alive-off (or tell it it may go idle; closing a
  session, skill copier-agent-workflow-close-session, runs it) and
  copier-agent-workflow-keep-alive-on (the job again, ping-only on request).

Per project you answer (copier.yml): `project_name` (required), the version control (`vcs`: git or
svn, [SVN projects](#svn-projects)), topic, actor and
cross-cutting labels, the docs folder, the gate command, the agents in use, the template's
devcontainer (with its Python and Node versions) or a devcontainer of the project's own, the form
of the Claude Code skill entries, and the skill folders of a
vendored layer (if any). The answers copied into `backlog/config.yml` (labels, `docs_dir`,
`skill_dirs`, `claude_skill_links`) change there later, not with `copier update --data`.
A part with work and knowledge of its own (a board revision in a monorepo) can carry a second
copy of the method: `copier copy` into its folder, then list the folder in `nested_copies` of the
root `backlog/config.yml` (the root's precommit, check.py and MCP files then cover it).

| Agent (`agents`) | reads skills from | MCP file written by `mcp.py` | hook registered by `guard.py` | CLI installed by `setup.sh` |
|---|---|---|---|---|
| claude-code | `.claude/skills/` only: one entry per skill (stub or symlink) | `.mcp.json` + `permissions.allow` in `.claude/settings.json` | `hooks.PreToolUse` in `.claude/settings.json` (Copilot reads it too) | yes |
| codex | `.agents/skills/` | `.codex/config.toml` (marked block; trusted projects only) | `.codex/hooks.json` (trusted projects only; Codex does not enforce a deny on `apply_patch` yet) | `@openai/codex` |
| cursor | `.agents/skills/`, `.cursor/skills/`, also `.claude/skills/` (shows each skill twice next to Claude entries) | `.cursor/mcp.json` | `.cursor/hooks.json` (`failClosed`) | – (IDE) |
| cline | `.agents/skills/`, `.cline/skills/`, also `.claude/skills/` | per user: `~/.cline/data/settings/cline_mcp_settings.json` (merged, never checked) | `.clinerules/hooks/PreToolUse` (runs only with "Enable Hooks" on: `cline.py`) | – (VS Code extension) |
| opencode | `.opencode/skills/`, `.agents/skills/`, `.claude/skills/` (one entry per name: the `.agents/skills/` skill, not the Claude stub) | `opencode.json` (shared with kilo; also `instructions`: AGENTS.workflow.md) and `.opencode/opencode.json` (servers with `${env:…}`) | `.opencode/plugins/agent-guard.ts` (OpenCode 2 permission `evaluate` hook: subagents, and MCP tools with their arguments, also those a Code Mode `execute` program calls) | release binary to `~/.local/bin` |
| kilo | `.kilo/skills/`, `.agents/skills/`, `.claude/skills/` | `.kilo/kilo.json` (the shared servers and `instructions`, its own keys kept) and, while Kilo still falls back to it, `opencode.json`; servers with `${env:…}` per user in `~/.config/kilo/kilo.json` (merged, never checked) | `.kilo/plugins/agent-guard.ts` (OpenCode 1 `tool.execute.before`: Kilo is an OpenCode fork, still on its 1.x API; subagents and MCP tools too, an MCP tool told by Kilo's running server list) | `@kilocode/cli` (the VS Code extension `kilocode.kilo-code` bundles its own) |

The Claude Code entries go once Claude Code reads `.agents/skills/` (anthropics/claude-code#31005).

A project may vendor a shared layer (a subtree or submodule with its own rules, skills and
`.wiki/`); the tools run in their own copy's root, so the layer can carry this method too.

## Use

```bash
pipx install copier            # or: pip install copier; or run it as: uvx copier copy ...
copier copy --trust --vcs-ref <tag> --defaults --overwrite gh:mkaiser/copier-agent-workflow . \
    --data project_name=<name> --data 'topic_labels=[...]' \
    --data 'agents=[claude-code, codex]'            # lists in YAML; the questions: copier.yml
```

In a git repository with a clean tree (a Subversion working copy: [SVN projects](#svn-projects)): `--trust` lets the template's task run (it renders devcontainer.json; copier refuses the copy without it), `--defaults` answers what `--data` leaves open,
`--overwrite` replaces a file the project already has (each shows in `git diff`, and
copier-agent-workflow-port-method merges its project specifics back), except `AGENTS.md`,
`backlog/config.yml`, the milestones, `.agents/mcp.json`, `.githooks/pre-commit` and `pre-push`, the
devcontainer's `project.jsonc` and `Dockerfile` and `.vscode/extensions.json`, which are never overwritten (`.wiki/AGENTS.md` is llmwiki's, copier never writes it). The AGENTS.md
skeleton is written to `.agents/AGENTS.skeleton.md` either way.

On Windows (`core.fileMode=false`) `git add` drops the executable bits of the copied scripts:
run `bash .agents/tools/setup.sh` after `git add`, before the first commit (it stages the bits of
files already in the index), or `git
update-index --chmod=+x` on each file `python3 backlog/tools/check.py` names. In Git Bash,
put Windows folders on `PATH` as `/c/...`, never `C:/...`: the colon splits `PATH` and
breaks every command lookup without an error.

Then let an agent run the skill **copier-agent-workflow-port-method** with you: AGENTS.md,
tools (`.agents/tools/setup.sh` from the install script or devcontainer, MCP servers in
`.agents/mcp.json`), gate wiring, migrating the existing todo list, wiki, recurring tasks.

backlog/ alone, without copier, needs what `backlog/config.yml` and the milestones of the
template hold (labels incl. `recurring`, `topic_labels`, `actor_labels`, `docs_dir`,
`skill_dirs`, `claude_skill_links`, the five milestones), the skills in `.agents/skills/`,
`stubs.py`, and `.agents/tools/precommit.sh` called from a pre-commit hook.

Update later with the skill **copier-agent-workflow-update** (`copier update` in a
temporary worktree, because copier refuses a dirty tree, then `setup.sh`; in Subversion:
`svn_update.py`, [SVN projects](#svn-projects)). CHANGELOG.md lists
what each version needs by hand.

## SVN projects

A project that lives in Subversion answers `vcs: svn` (`--data vcs=svn`). The method then works
without git hooks and without an index; git is still needed as a program (copier fetches the
template with it, `setup.sh` installs llmwiki with it), not as the project's repository. Needs
the `svn` command-line client 1.8 or newer on PATH (tested with 1.14).

What differs from a git project:

| | git | svn |
|---|---|---|
| Checks on commit | `.githooks/pre-commit` runs `.agents/tools/precommit.sh` | no hook: run `bash .agents/tools/precommit.sh` before `svn commit` |
| Newest revision | `git log @{u}..HEAD` before a push | `precommit.sh` refuses a working copy that is behind (`svn status -u`): `svn update`, then again; the gate (`--all`) only warns, so it also runs offline |
| What a check reads | the index (`--staged`) | the working copy (`--staged` means the same) |
| `backlog/SUMMARY.md` | rendered into the commit by the hook | rendered by `precommit.sh`; commit it with the task files |
| Rules for agents | `## Git` in AGENTS.workflow.md | `## Subversion` there |
| Guard module | `git_bypass.py` | `svn_safe.py`: no `svn commit` without paths, no `svn revert -R .`, no `svn cleanup --remove-unversioned` / `--remove-ignored`, no `svn switch` / `relocate` |
| Not rendered | | `.githooks/`, `.gitattributes`, `prepush.sh`, `stale_index.py`, `commit.py` |
| Update | `copier update` in a temporary worktree | `.agents/tools/svn_update.py` (below) |
| VS Code | Git Graph | [SVN](https://marketplace.visualstudio.com/items?itemName=johnstoncode.svn-scm) (`johnstoncode.svn-scm`): changes, diffs and the log in the Source Control view |

The tools ask the working copy which version control holds it (`backlog/tools/vcs.py`), never the
answer: a git clone inside an svn working copy (a vendored layer, `svn:ignore`d) is checked as
git, the project around it as svn.

**Set up** (in the working copy's root, after `svn update`):

```bash
copier copy --trust --vcs-ref <tag> --defaults gh:mkaiser/copier-agent-workflow . \
    --data project_name=<name> --data vcs=svn
bash .agents/tools/setup.sh      # toolchain, skill entries, MCP files, the guard; svn:executable where missing
svn status                       # the new files: `svn add` those of the method, then commit them
```

`__pycache__` folders need no `svn:ignore` (svn's default `global-ignores` covers them). The
template's scripts are stored with LF line endings: give them no `svn:eol-style native`, or a
Windows checkout breaks the shell scripts.

**Every day**: `svn update`, work, then `bash .agents/tools/precommit.sh` and the project's gate,
then `svn commit <paths> -F <message file>`. A commit is on the server at once, so agents commit
only when asked. TortoiseSVN's commit dialog and the VS Code extension's commit button run none
of the checks: run `precommit.sh` first.

**Login**: svn logs in as the local account by default (in a devcontainer: `user`). Name yours
once (`svn update --username <name>`), or for good in `~/.subversion/servers`:

```ini
[groups]
myserver = svn.example.org

[myserver]
username = <name>
```

The template's devcontainer (`devcontainer=true`) installs Subversion and mounts the host's
`~/.subversion-devcontainer/` as the container's `~/.subversion`, so this file and a saved login
survive a rebuild (the container's own, not the host's: Windows keeps its logins encrypted elsewhere).

**Update** to a newer version of the method (skill copier-agent-workflow-update): copier updates
only a clean git repository, so `svn_update.py` lends it a temporary one.

```bash
python3 .agents/tools/svn_update.py start <tag> [--data key=value ...]   # copier update there; prints its path and the conflicts
                                 # (start --recopy <tag> ...: copier recopy, skill copier-agent-workflow-mainline)
# resolve conflicts in that folder (an ordinary git repository)
python3 .agents/tools/svn_update.py finish <path>    # copy back, svn add / svn rm; refuses when the working copy changed meanwhile
bash .agents/tools/setup.sh && bash .agents/tools/precommit.sh     # then svn commit <paths>
```

Versioned files over 1 MiB (board files, PDFs) are not copied into the temporary repository. A
project rendered before the svn mode has neither the script nor `backlog/tools/vcs.py`: copy both
from a clone of the template into the same places once (`template/backlog/tools/vcs.py`,
`template/.agents/tools/{% if vcs == 'svn' %}svn_update.py{% endif %}` as
`.agents/tools/svn_update.py`), then `start <tag> --data vcs=svn`; the update removes the git-only
files (`svn rm`).

**A working copy on a Windows drive, used from a Linux container** (a bind mount, files owned by root): a
large `svn commit` can end with `Commit succeeded, but other errors follow` and `Failed to run the WC DB
work queue` (seen once, svn 1.14, 84 paths; a later commit of 2 paths was fine). The commit is on the
server then: do not commit again. The working copy is locked and the file the message names is missing;
its content is in a file `svn-XXXXXX` in the working copy's root. Run `svn cleanup`, copy that temporary
file to the missing file's path, and repeat until `svn cleanup` succeeds and `svn status` is empty; never
`svn cleanup --remove-unversioned` there. To avoid it, commit a large change (such as an update of the
method) with the host's svn client once `precommit.sh` passed in the container.

## Devcontainer and toolchain

`.agents/tools/setup.sh` installs and wires the agent toolchain:
- uv, gh, copier, Backlog.md, llmwiki (`llmwiki-mcp`) and the CLIs of the agents in `agents`,
  each at its newest release, looked up on every run (offline: the installed one stays); a
  warning when `~/.local/bin` is not on the caller's PATH or another copy shadows a tool;
- PDF tools for the agents: poppler-utils (`pdftotext`, `pdfinfo`, `pdftoppm`; apt through
  passwordless sudo, only when missing) and PyMuPDF (`import pymupdf`; pip into the user site,
  newest release; on an externally managed Python, PEP 668, with `--break-system-packages`). PyMuPDF is AGPL-3.0: a project importing it in its own code takes on that licence;
- `core.hooksPath .githooks` (not in a copy vendored into another repo), the skill entries
  (`backlog/tools/stubs.py`), every agent's MCP file (`.agents/tools/mcp.py`), every agent's
  pre-tool hook (`.agents/tools/guard.py --write`).

It takes no options and can run any number of times. A failed update only warns (the installed
copy stays); a tool still not installed at the end (download failed, npm or uv missing), or a
failing `stubs.py` or `mcp.py`, gives exit code 1, so the calling script sees it. It needs Linux or WSL, bash, Node.js 22+,
Python 3, git and curl; npm global installs (Backlog.md, codex) use sudo where npm's prefix
belongs to root (passwordless, it runs unattended) or a user-owned prefix. On macOS install gh
yourself first. Run it in one of three ways:

1. **The template's devcontainer** (`--data devcontainer=true`), in layers:
   `.agents/tools/devcontainer.py` merges three kinds of JSONC file (devcontainer.json's keys,
   comments allowed) into `.devcontainer/devcontainer.json` (generated, never edited):
   - `.devcontainer/base.jsonc`: the template's part below, rewritten by every `copier update`;
   - the **layers** of vendored layers (e.g. `.devcontainer/agentic-eda.jsonc`, each written by
     its layer), in the order of the list `layers` in `project.jsonc`;
   - `.devcontainer/project.jsonc`: the project's own entries, last; written once, then the
     project's (as `.devcontainer/Dockerfile`).

   Merge per key: maps merged, lists appended (an entry already present skipped), a lifecycle
   command chained after the earlier ones (`initializeCommand` with ` && `, which cmd.exe
   reads; the others with `; `), any other value replaced (`build`, `workspaceFolder`); a
   file's `replace` map sets keys outright (a layer that takes over `postStartCommand`). Every
   `.devcontainer/*.jsonc` must be listed in `layers` and every listed file must exist.
   copier runs `devcontainer.py` after copy and update (a task: `--trust`); by hand after a
   change to `project.jsonc` or a layer. The pre-commit hook runs `devcontainer.py --check`.
   It never overwrites a `devcontainer.json` without its generated header (one written by
   hand): it prints the diff instead (inside `copier update` copier merges such a file into the
   render, conflict markers included: the migration in the CHANGELOG). A repository without a copy of the method whose
   devcontainer opens a vendored copy as its workspace (an agentic-eda hub) renders its own
   `devcontainer.json` on that copy's base: `python3 <copy>/.agents/tools/devcontainer.py --project .`.
   - **Host:** Docker (Docker Desktop on Windows/macOS, Docker Engine on Linux/WSL) and VS Code
     with the *Dev Containers* extension (Cursor has its own Dev Containers support). Then
     *Dev Containers: Reopen in Container*. The first build takes a few minutes and needs
     internet.
   - **Image:** the official `python` image (Debian trixie) at `python_version` (default:
     the newest stable; pin what the project's stack supports), Node.js at `node_version`
     copied from the official `node` image, git, curl, jq, the non-root sudo user `user`,
     `~/.local/bin` on PATH, `en_US.UTF-8`. It installs only Debian packages; the agent
     toolchain is downloaded after the start by `setup.sh` (a failed first download: exit code 1).
     `host.docker.internal` reaches the host also on plain Docker Engine.
   - **Agent homes:** the homes of the chosen agents are bind-mounted from the host
     (`~/.claude`, `~/.codex`, `~/.cursor`), so logins, settings and memory
     survive a rebuild. With claude-code, `CLAUDE_CONFIG_DIR` points into the mount, so
     `.claude.json` (onboarding, project trust, user MCP servers) survives too, and
     `GH_CONFIG_DIR` keeps the container's `gh auth login` there.
     `initializeCommand` creates the folders on the host first (`.agents/tools/init-host.ps1`
     on Windows, `init-host.sh` elsewhere, both reading the `source=` entries of `mounts`); a
     missing source stops the start. The path is `${localEnv:HOME}${localEnv:USERPROFILE}`: Windows sets only
     `USERPROFILE`, Linux and macOS only `HOME`. The host's agent settings (hooks with host
     paths, too) apply in the container.
   - **Extensions:** the agents' VS Code extensions, the Backlog.md board, Git Graph (the
     sessions' commits on the shared worktree), the Mermaid preview (diagrams in docs and the
     wiki).
   - **Cline** (`cline` in `agents`): its chat history and its API provider (`providers.json`,
     `CLINE_PROVIDER_SETTINGS_PATH`) are mounted from the host's `~/.cline/devcontainer/`
     (`chat/`, `shared/`); the rest of `~/.cline` stays per container. The provider is entered once and every
     container of every project uses it: `initializeCommand` writes a placeholder
     `providers.json` (user-only) when there is none; fill in `baseUrl`, `apiKey` and `model`
     on the host (Windows: `%USERPROFILE%\.cline\devcontainer\shared\providers.json`), or set the provider
     in Cline's UI while there is no shared file (Cline's core copies it there; a later UI change
     stays in that container).
     `.agents/tools/cline.py` (run by `setup.sh`) seeds a missing shared file from the
     container's own, reports the provider (never the key), and turns Cline's "Enable Hooks"
     back on, without which Cline skips the agent guard. Cline's extension reads only its own
     `~/.cline/data` (the core reads the shared path), so in a fresh container `cline.py` copies
     the shared file there and writes provider, model and the welcome flag into its
     `globalState.json` (LiteLLM; other providers: the model is chosen once in the UI).
   - **OpenCode, Kilo** (`opencode`, `kilo` in `agents`): data (sessions in SQLite, `auth.json`)
     and user config are mounted from the host's `~/.opencode-devcontainer/` and
     `~/.kilo-devcontainer/` (`data/`, `config/`): a folder of their own, not the host's
     OpenCode or Kilo, whose process must not share the session database with the container.
     Both read `AGENTS.md` themselves; `AGENTS.md`'s `@AGENTS.workflow.md` is Claude Code's
     import, so `mcp.py` names AGENTS.workflow.md in `instructions` of `opencode.json` and of
     `.kilo/kilo.json`. Kilo installs its plugin package under `.kilo/` on its first start, with a
     `.gitignore` there that ignores it and itself; `.kilo/kilo.json` is committed.
   - **Start:** `postCreateCommand` and `postStartCommand` both run
     `bash .agents/tools/setup.sh`; after the first start it only checks and rewrites.
     `"waitFor": "postStartCommand"` makes VS Code connect only after that: an agent started
     earlier would find no binary for its MCP servers. A normal start waits seconds; the first
     one after a rebuild minutes, because the toolchain is installed again.
     `postAttachCommand` drops the `safe.directory` entries a Windows host's `~/.gitconfig`
     brings in (`C:/...`), on which git warns at every call, and adds the workspace folder: its
     bind mount from a Windows folder shows up owned by root, and git refuses the repository.
     `setup.sh` runs before that and trusts it in git's system config for its own git steps.
   - **Adapt it in the project** (`project.jsonc`, then `python3 .agents/tools/devcontainer.py`):
     - apt packages in the Dockerfile;
     - more mounts in `mounts`: a read-only secrets folder, or
       `type=tmpfs,target=${containerWorkspaceFolder}/<dir>` to hide a folder from the agents;
     - variables in `containerEnv`;
     - after a change to devcontainer.json or the Dockerfile: *Rebuild Container*.
2. **A devcontainer of the project's own**, not merged from layers: answer
   `devcontainer=false` and `own_devcontainer=true` (no `.vscode/extensions.json` is written
   beside it). A vendored layer that adds to the devcontainer uses 1 with a layer file instead.
   - Call `bash .agents/tools/setup.sh` from `postCreateCommand` and `postStartCommand`, or
     from the project's own setup script before its own steps.
   - Mount the agent homes (and set `CLAUDE_CONFIG_DIR`, `GH_CONFIG_DIR`), create their
     sources with the `initializeCommand` of 1, set `"waitFor": "postStartCommand"` and
     the `postAttachCommand`, as in 1; install the extensions of 1.
   - The image: the prerequisites above, `~/.local/bin` on PATH.
3. **No container:** run `bash .agents/tools/setup.sh` on the machine (the prerequisites
   above, `~/.local/bin` on PATH). Run it again after every `copier update`.
   `.vscode/extensions.json` (written once, then the project's) recommends the extensions of
   1; VS Code offers them when the folder opens.

After `copier update`: run `setup.sh` (the skill copier-agent-workflow-update does; in a container the next
start does), so new releases, skill entries and MCP files arrive. A changed `devcontainer.json`
(the update re-renders it) and changes to the project's Dockerfile need a rebuild.

Pitfalls:
- MCP servers go into `.agents/mcp.json`, never into `.mcp.json` or the other rendered files.
  A secret is never written there: `${env:NAME}` takes it from the environment, and `mcp.py`
  writes each agent's form (Claude `${NAME}`, Cursor `${env:NAME}`, Codex
  `bearer_token_env_var` / `env_http_headers` / `env_vars`). Codex has no interpolation, so
  `${env:NAME}` elsewhere (inside a longer header, an argument, the url) stops `mcp.py` with an
  error. Some Cursor versions do not resolve `${env:…}` in the headers of remote servers.
  OpenCode reads `{env:NAME}`; Kilo rejects a project config holding one (environment
  references only in user config), so such a server goes to `.opencode/opencode.json` and to
  Kilo's per-user file, never to the shared `opencode.json`.
  Commit the rendered project files (`.mcp.json`, `.claude/settings.json`, `.cursor/mcp.json`,
  `.codex/config.toml`, `opencode.json`, `.opencode/opencode.json`, `.kilo/kilo.json`, the guard plugins): the
  pre-commit hook compares them with the source. `mcp.py` only
  adds the read-only tools to Claude's `permissions.allow`; it never removes an entry.
- After the first `setup.sh`, restart the agent session: Claude Code asks to approve the
  project's MCP servers, Codex to trust the project (it loads `.codex/config.toml` only then).
- Alpine/musl hosts (e.g. the Home Assistant OS SSH add-on, whose home is recreated on every
  start): put `~/.local/bin` on PATH for the processes the agent starts from, not only
  interactive shells: an `init_commands` entry
  `echo 'export PATH="$HOME/.local/bin:$PATH"' > /root/.zshenv` before `setup.sh` (zsh reads
  it in every shell, also the one starting the VS Code server). Backlog.md publishes glibc
  binaries only: its CLI does not run there; `setup.sh` warns, `check.py` skips
  `backlog doctor`.
- A root `.gitattributes` (`* text=auto eol=lf`, written once) keeps every text file LF, also in
  a Windows checkout under `core.autocrlf=true`, where CRLF files show as modified in the
  container. `setup.sh` and the hook run in bash: `.agents/tools/`, `.githooks/` and
  `.wiki/tools/` carry a `.gitattributes` (LF) of their own, which also holds in a project
  with a root `.gitattributes` of its own. The template repository's own `.gitattributes` keeps
  its files LF in copier's clone, also under `core.autocrlf=true`.
- The hook runs on every commit of the repository, also one made on a Windows host outside
  the container (`core.hooksPath` is repo config): without a working `python3` there it skips
  the checks with a warning; the next commit from the container runs them.
- A Windows shell that also sets `HOME` (Git Bash/MSYS) and starts VS Code breaks the mount
  path: start VS Code from the Start menu or `cmd`.
- No double quote in `initializeCommand`: the devcontainer CLI hands it to `cmd.exe /c` with
  `"` escaped as `\"`, which cmd keeps, so a quoted path fails on Windows ("syntax ...
  incorrect"). Typed into cmd by hand the same string works, so test with `cmd /c "..."`.

## Prompts

Paste one into the coding agent, in the project's root.

### Migrate a project

```text
Migrate this repository to the working method copier-agent-workflow
(https://github.com/mkaiser/copier-agent-workflow). Read its README and CHANGELOG first.

1. Prerequisites for the copy: git, Python 3, copier >= 9.8 (or `uvx copier`). Backlog.md,
   llmwiki and the agent CLIs come later from `.agents/tools/setup.sh` (port-method step 2);
   do not pin them in the project's install script.
2. Survey the repo before copying anything: existing AGENTS.md / CLAUDE.md, the todo list,
   backlog or issue list, the docs folder, the gate (the full check command), the agents in
   use, a devcontainer, existing MCP servers, vendored layers (submodule, subtree: update them
   to their newest version first), parts that need a backlog and wiki of their own (nested
   copies). Then propose the copier answers to me and wait
   for my OK: project_name; topic_labels (5-12 subjects the work falls into); actor_labels
   (default: agent, agent-live, person); cross_labels; docs_dir; gate_command; agents;
   devcontainer (with it python_version, node_version; without it own_devcontainer);
   claude_skill_links; skill_dirs (skills of a vendored shared layer, if any).
3. If the worktree is not clean, work in a temporary worktree (`git worktree add --detach`)
   and fast-forward afterwards; never stash or commit my uncommitted changes.
4. Run `copier copy --trust --vcs-ref <newest tag> --defaults --overwrite
   gh:mkaiser/copier-agent-workflow . --data <key>=<value> ...` with the agreed answers
   (lists in YAML: `--data 'agents=[claude-code, codex]'`).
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
`.agents/skills/copier-agent-workflow-update/SKILL.md`.

1. Current version: `_commit` in `.copier-answers.yml`. Latest: the newest tag of
   https://github.com/mkaiser/copier-agent-workflow (`git ls-remote --tags`).
2. Read CHANGELOG.md for every version in between and show me the manual steps and any new
   copier questions before changing anything.
3. Update in a temporary worktree (copier refuses a dirty tree), resolve conflicts keeping
   this project's adaptations, run `bash .agents/tools/setup.sh` (newest releases, skill entries, MCP
   files), `python3 backlog/tools/derive.py`, the CHANGELOG's manual steps, carry the changes
   of `.agents/AGENTS.skeleton.md` into AGENTS.md, then the gate.
4. Commit there, fast-forward the main worktree, remove the temporary worktree. Push only
   when I say so.
5. Report: old -> new version, manual steps done, conflicts and how you resolved them.
```

## Requirements

For the copy: git, Python 3, copier ≥ 9.8; a project in Subversion also the `svn` client (1.8+). For `setup.sh` (it installs the rest): Linux or
WSL (or the devcontainer), bash, curl, Node.js 22+.

## Licence

MIT
