#!/usr/bin/env bash
# Copy the template into an empty repo, create tasks with the Backlog.md CLI, and require the
# backlog validator to pass. Needs copier and the `backlog` CLI on PATH.
set -euo pipefail
# `producer | has <grep args>`: grep -q on the whole output. A plain `| grep -q` exits at the first
# match, and a producer still writing then dies of SIGPIPE, which pipefail turns into a failure.
has() { local out; out=$(cat); grep -q "$@" <<<"$out"; }
SRC=$(cd "$(dirname "$0")/.." && pwd)
# every mktemp below lands in one folder, removed on exit: a failing run leaves nothing behind either
TMPROOT=$(mktemp -d); export TMPDIR="$TMPROOT"
trap 'cd /; rm -rf "$TMPROOT"' EXIT
DST=$(mktemp -d)
cd "$DST"
git init -q -b main
git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo "$SRC" . >/dev/null
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null
python3 backlog/tools/stubs.py
# v0.16.0: the agent guard - registered for claude-code first in PreToolUse, a project's own entry
# kept and nothing doubled; the hook answers each agent in its form; a commit around the hook,
# a missing guard script, a layer's module and a broken module block.
python3 .agents/tools/guard.py --selftest >/dev/null
python3 .agents/tools/guard.py --check
python3 - <<'EOF'
import json
pre = json.load(open(".claude/settings.json"))["hooks"]["PreToolUse"]
assert pre[0]["matcher"] == "*" and ".agents/tools/guard.py" in pre[0]["hooks"][0]["command"], pre
p = ".claude/settings.json"; d = json.load(open(p))
d["hooks"]["PreToolUse"].append({"matcher": "Read", "hooks": [{"type": "command", "command": "own-hook.sh"}]})
json.dump(d, open(p, "w"), indent=2)
EOF
python3 .agents/tools/guard.py --write >/dev/null && python3 .agents/tools/guard.py --check
test "$(grep -c 'agents/tools/guard.py' .claude/settings.json)" = 1 && grep -q own-hook.sh .claude/settings.json
CMD=$(python3 -c "import json; print(json.load(open('.claude/settings.json'))['hooks']['PreToolUse'][0]['hooks'][0]['command'])")
hook() { local rc=0; printf '%s' "$1" | env -u CLAUDE_PROJECT_DIR bash -c "$CMD" >"$DST/.hook.out" 2>"$DST/.hook.err" || rc=$?; echo "$rc"; }
test "$(hook '{"tool_name":"Bash","tool_input":{"command":"git commit --no-verify -m x"}}')" = 2
grep -q 'git_bypass.py' "$DST/.hook.err"
# a call the guard cannot read, or a guard that dies (Windows' python3 alias exits 49), blocks
test "$(hook '{"tool_name":["Bash"],"tool_input":{}}')" = 2
test "$(hook '{"tool_name":"Bash"')" = 2
mkdir "$DST/.fakepy" && printf '#!/bin/sh\nexit 49\n' > "$DST/.fakepy/python3" && chmod +x "$DST/.fakepy/python3"
test "$(PATH="$DST/.fakepy:$PATH" hook '{"tool_name":"Bash","tool_input":{"command":"ls"}}')" = 2
rm -r "$DST/.fakepy"
test "$(hook '{"tool_name":"Bash","tool_input":{"command":"git commit -m \"no --no-verify here\""}}')" = 0
test "$(hook '{"preToolUse":{"toolName":"execute_command","parameters":{"command":"git commit -n"}}}')" = 0
grep -q '"cancel": true' "$DST/.hook.out"
test "$(hook '{"hook_event_name":"beforeShellExecution","cursor_version":"2","command":"git status"}')" = 0
grep -q '"permission": "allow"' "$DST/.hook.out"
mkdir -p layer/.agents/guards && printf 'def check(call):\n    return "secret" if any("secret" in p for p in call.paths()) else None\n' > layer/.agents/guards/secrets.py
test "$(hook '{"tool_name":"Read","tool_input":{"file_path":"a/secret.txt"}}')" = 2
test "$(hook '{"tool_name":"Read","tool_input":{"file_path":"a/open.txt"}}')" = 0
printf 'def check(call):\n    return 1/0\n' > layer/.agents/guards/broken.py
test "$(hook '{"tool_name":"Read","tool_input":{"file_path":"a/open.txt"}}')" = 2
grep -q 'guard broken.py failed' "$DST/.hook.err"
rm -rf layer "$DST/.hook.out" "$DST/.hook.err"
E=$(mktemp -d); rc=0; (cd "$E" && echo '{}' | env -u CLAUDE_PROJECT_DIR bash -c "$CMD" 2>/dev/null) || rc=$?; test "$rc" = 2; rm -rf "$E"
# codex and cursor get their own files; an unknown argument exits 2
cp .copier-answers.yml "$DST/.answers.bak"
python3 - <<'EOF'
import re
p = ".copier-answers.yml"; s = open(p).read()
s = re.sub(r"^agents:.*?(?=^\S)", "agents: [claude-code, codex, cursor]\n", s, flags=re.S | re.M)
open(p, "w").write(s)
EOF
python3 .agents/tools/guard.py --write >/dev/null && python3 .agents/tools/guard.py --check
python3 - <<'EOF'
import json
c = json.load(open(".codex/hooks.json"))["hooks"]["PreToolUse"][0]
assert c["matcher"] == "*" and ".agents/tools/guard.py" in c["hooks"][0]["command"], c
k = json.load(open(".cursor/hooks.json"))
assert k["version"] == 1 and all(k["hooks"][e][0]["failClosed"] for e in ("beforeShellExecution", "beforeReadFile", "beforeMCPExecution")), k
EOF
mv "$DST/.answers.bak" .copier-answers.yml; rm -rf .codex .cursor
rc=0; python3 .agents/tools/guard.py --bogus 2>/dev/null || rc=$?; test "$rc" = 2
test -z "$(find .agents -name __pycache__)"
# Without a devcontainer, .vscode/extensions.json recommends the agents' extensions and the method's.
python3 -c 'import json, re, sys; r = json.loads(re.sub(r"(?m)^\s*//.*$", "", open(".vscode/extensions.json").read()))["recommendations"]
sys.exit(r != ["anthropic.claude-code", "ysamlan.vscode-backlog-md", "mhutchie.git-graph", "bierner.markdown-mermaid"])'
# v0.8.0: a devcontainer of the project's own installs the extensions: no .vscode/extensions.json
O=$(mktemp -d); (cd "$O" && git init -q -b main && copier copy --trust --defaults --vcs-ref HEAD \
    --data project_name=demo --data own_devcontainer=true "$SRC" . >/dev/null && test ! -e .vscode/extensions.json)
rm -rf "$O"
backlog task create "First task" -m Next -l infra,agent -d "Do the first thing." --priority medium --plain >/dev/null
backlog task create "Second task" -m Next -l repo,person --dep T-001 -d "Then the second." --priority medium --plain >/dev/null
backlog task create "Weekly review" -m Recurring -l repo,agent --due-date 2000-01-03 -d "Review weekly." --plain >/dev/null
python3 backlog/tools/derive.py
python3 backlog/tools/summary.py
git add -A && git commit -qm init
python3 backlog/tools/check.py
python3 backlog/tools/check.py --staged
# Start now: the Ready agent tasks by priority; an open task outside Recurring needs a priority.
grep -q '^### Agent (1)$' backlog/SUMMARY.md
grep -q '^| \[T-001 (First task)\].*| medium | agent | Next | 1 | Do the first thing. |$' backlog/SUMMARY.md
f=$(ls backlog/tasks/t-001*.md); sed -i '/^priority:/d' "$f"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "priority None: set one of high, medium, low"
git checkout -q -- "$f"
# v0.16.2: `create -p` mints a sub-id; check.py names the fix (a part keeps an id of its own).
backlog task create "Sub part" -p T-001 -m Next -l repo,agent -d "A part." --priority medium --plain >/dev/null
{ python3 backlog/tools/check.py 2>&1 || true; } | has "is a sub-id (\`backlog task create -p\`)"
git checkout -q -- backlog && git clean -qfd backlog
python3 backlog/tools/check.py
python3 backlog/tools/next.py | grep -A1 '^Recurring, due:' | has 'T-003 (Weekly review)'
# An event-triggered recurring task (no due_date) is listed with its event, never hidden.
F=$(ls backlog/tasks/t-003*.md); cp "$F" "$DST/.t003"
python3 - "$F" <<'EOF2'
import re, sys
s = open(sys.argv[1]).read()
s = re.sub(r"(?m)^due_date:.*\n", "", s).replace("\n---\n", '\nrequires: ["event: image bump"]\n---\n', 1)
open(sys.argv[1], "w").write(s)
EOF2
python3 backlog/tools/next.py | grep -A1 '^Recurring, on event' | has 'T-003 (Weekly review).*event: image bump'
# a recurring trigger is a due_date or an event:, never another kind
sed -i 's/"event: image bump"/"go: the maintainer says so"/' "$F"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "a Recurring task's trigger is a due_date or an \`event:\`"
sed -i 's/"go: the maintainer says so"/"event: image bump"/' "$F"
# Without the CLI's doctor (the pre-commit run): a dependency cycle, an archived id used twice
# and an archived file that does not parse are findings of check.py itself.
G=$(ls backlog/tasks/t-001*.md); cp "$G" "$DST/.t001"
python3 - "$G" <<'EOF2'
import re, sys
s = open(sys.argv[1]).read()
s = re.sub(r"(?m)^dependencies:.*\n(?:[ \t]*- .*\n)*", "", s).replace("\n---\n", '\ndependencies: ["T-002"]\n---\n', 1)
open(sys.argv[1], "w").write(s)
EOF2
{ python3 backlog/tools/check.py 2>&1 || true; } | has "T-001 waits on itself (a dependency cycle through T-002)"
cp "$DST/.t001" "$G"; rm "$DST/.t001"
mkdir -p backlog/archive/tasks
printf -- '---\nid: T-900\ntitle: Old one\n---\n' > "backlog/archive/tasks/t-900 - Old-one.md"
printf -- '---\nid: T-900\ntitle: Old two\n---\n' > "backlog/archive/tasks/t-900 - Old-two.md"
printf 'no front matter\n' > "backlog/archive/tasks/t-901 - Broken.md"
python3 backlog/tools/check.py > "$DST/.arch" 2>&1 || true
grep -q "id 'T-900' is also backlog/archive/tasks/t-900 - Old-one.md" "$DST/.arch"
grep -q "t-901 - Broken.md: no frontmatter (an archived task" "$DST/.arch"
rm "$DST/.arch" backlog/archive/tasks/t-90[01]*.md
# Backlog.md 2.0: its nested maps parse whatever CLI runs here, and the key after one is still read;
# an unknown nested key still fails; `statuses` ending in Done and a file in completed/ are findings.
python3 - <<'EOF2'
import sys
sys.path.insert(0, "backlog/tools")
import backlog_files as bf
fm, _ = bf.parse("---\nid: T-1\nfield_updated_at:\n  status: 'x'\nlabels:\n  - repo\nworkflow_history:\n"
                 "  - at: 'x'\n    from: Ready\n    status: WIP\npriority: high\n---\nbody")
assert fm["labels"] == ["repo"] and fm["priority"] == "high" and "status" not in fm, fm
try:
    bf.parse("---\nid: T-1\nother:\n  a: b\n---\n")
except ValueError:
    pass
else:
    raise SystemExit("an unknown nested key parsed")
EOF2
cp backlog/config.yml "$DST/.cfg"; sed -i '/^statuses:/s/, "Recurring"\]/]/; /^statuses:/s/\["Decision"/["Recurring", "Decision"/' backlog/config.yml
mkdir -p backlog/completed && printf -- '---\nid: T-902\ntitle: Moved\n---\n' > "backlog/completed/t-902 - Moved.md"
python3 backlog/tools/check.py > "$DST/.done" 2>&1 || true
grep -q "\`statuses\` ends in 'Done'" "$DST/.done"
grep -q "t-902 - Moved.md: finished tasks belong in backlog/archive/tasks/" "$DST/.done"
mv "$DST/.cfg" backlog/config.yml; rm -r "$DST/.done" backlog/completed
# A due_date that is no ISO date: check.py fails it, next.py names it instead of mis-sorting it.
cp "$DST/.t003" "$F"; sed -i "s/^due_date:.*/due_date: '14.12.2099'/" "$F"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "due_date '14.12.2099' is no date"
python3 backlog/tools/next.py | grep -A1 '^Bad due_date' | has 'T-003 (Weekly review)'
if python3 backlog/tools/next.py | grep -A1 '^Recurring, due:' | has 'T-003'; then exit 1; fi
cp "$DST/.t003" "$F"; rm "$DST/.t003"
if python3 backlog/tools/next.py | has '^Recurring, on event'; then exit 1; fi
python3 backlog/tools/check.py
# A recurring task has a status of its own, never Ready: derive.py sets it, check.py holds it.
grep -qx 'status: Recurring' backlog/tasks/t-003*.md
sed -i 's/^status: Recurring$/status: Ready/' backlog/tasks/t-003*.md
if python3 backlog/tools/check.py >/dev/null 2>&1; then exit 1; fi
python3 backlog/tools/derive.py | has 'T-003: Ready -> Recurring'
python3 backlog/tools/check.py
grep -q '^| \[T-002 (Second task)\].*| Dependency | 1 |' backlog/SUMMARY.md
# v0.16.13: a Verify task names the run that proves it (an event: or hands: need, or an open dependency).
f=$(ls backlog/tasks/t-001*.md); cp "$f" "$DST/.t1"
sed -i 's/^status: Ready$/status: Verify/' "$f"
{ python3 backlog/tools/check.py 2>&1 || true; } | has 'a Verify task names the run that proves it'
sed -i 's/^dependencies: \[\]$/dependencies: []\nrequires:\n  - "event: next recreate"/' "$f"
python3 backlog/tools/derive.py >/dev/null; grep -qx 'status: Verify' "$f"
python3 backlog/tools/summary.py && python3 backlog/tools/check.py
cp "$DST/.t1" "$f"; python3 backlog/tools/summary.py
# v0.15.0: a waiting task's status names what unblocks it: the kind of each `requires:` entry,
# a dependency, milestone Decision; the first of WAITING wins. An entry without a kind fails.
backlog task create "Needs hands" -m Future -l repo,person -d "Needs a person." --priority medium --plain >/dev/null
f=$(ls backlog/tasks/t-004*.md)
sed -i 's/^\(milestone: .*\)$/\1\nrequires:\n  - "two free SATA ports"/' "$f"
if python3 backlog/tools/derive.py >/dev/null 2>&1; then exit 1; fi   # set -e ignores a `!` command
{ python3 backlog/tools/check.py 2>&1 || true; } | has "requires: 'two free SATA ports' needs a kind"
sed -i 's/^  - "two free SATA ports"$/  - "hands: two free SATA ports"/' "$f"
python3 backlog/tools/derive.py | has 'T-004: Ready -> Hands'
python3 backlog/tools/summary.py   # the maintainer's queue: a Hands task with its need
grep -q '^| \[T-004 (Needs hands)\].*| medium | Hands | Future |  | hands: two free SATA ports |$' backlog/SUMMARY.md
python3 backlog/tools/summary.py && python3 backlog/tools/check.py
sed -i 's/^  - "hands: two free SATA ports"$/  - "hands: two free SATA ports"\n  - "upstream-release: tool >= 2.0"/' "$f"
python3 backlog/tools/derive.py | has 'T-004: Hands -> Upstream-release'
sed -i 's/^dependencies: \[\]$/dependencies:\n  - T-001/' "$f"
python3 backlog/tools/derive.py | has 'T-004: Upstream-release -> Dependency'
sed -i 's/^  - "upstream-release: tool >= 2.0"$/  - "on-demand: a site that wants it"/' "$f"
python3 backlog/tools/derive.py | has 'T-004: Dependency -> On-demand'
python3 backlog/tools/next.py --waiting on-demand | has 'T-004 (Needs hands).*T-001 (First task); hands: two free SATA ports; on-demand: a site'
python3 backlog/tools/summary.py
grep -q '^Waiting (see \[Waiting\](#waiting)): On-demand 1, Dependency 1\.$' backlog/SUMMARY.md
grep -q '^### On-demand (1)$' backlog/SUMMARY.md
sed -i 's/^status: On-demand$/status: Hands/' "$f"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "status Hands but On-demand"
git rm -q --cached --ignore-unmatch "$f"; rm "$f"
python3 backlog/tools/derive.py; python3 backlog/tools/summary.py; python3 backlog/tools/check.py
test -f AGENTS.workflow.md && test ! -e AGENTS.general.md
grep -q '^# Agent instructions (demo)' .agents/AGENTS.skeleton.md
# Skills carry the template's name; backlog files are LF.
test -f .claude/skills/copier-agent-workflow-port-method/SKILL.md && test ! -e .agents/skills/port-method
grep -q '^name: copier-agent-workflow-close-session$' .agents/skills/copier-agent-workflow-close-session/SKILL.md
test "$(git check-attr eol -- backlog/tasks/x.md | cut -d' ' -f3)" = lf
# A project's own skill in .agents/skills gets its Claude Code stub.
mkdir -p .agents/skills/own-skill
printf -- '---\nname: own-skill\ndescription: A project skill.\n---\n\nBody.\n' > .agents/skills/own-skill/SKILL.md
python3 backlog/tools/stubs.py >/dev/null
grep -q 'Claude Code stub: follow `.agents/skills/own-skill/SKILL.md`' .claude/skills/own-skill/SKILL.md
git add -A && git commit -qm "own skill"
python3 backlog/tools/stubs.py | (! has .)   # the template's own stubs are already current
# A project .gitignore that hides the method's files (`.claude/`, Claude Code's local state lives
# there too) fails: the next skill entry would never reach a commit. A narrowed rule passes.
if [[ -f .gitignore ]]; then cp .gitignore "$DST/.gi"; else rm -f "$DST/.gi"; fi
echo '.claude/' >> .gitignore
{ python3 backlog/tools/check.py 2>&1 || true; } | has "matched by an ignore rule"
# v0.29.2: a commit runs the full ignore check only when it stages an ignore rule
python3 backlog/tools/check.py --staged
git add .gitignore; { python3 backlog/tools/check.py --staged 2>&1 || true; } | has "matched by an ignore rule"
git reset -q -- .gitignore
sed -i '/^\.claude\/$/d' .gitignore
printf '.claude/*\n!.claude/settings.json\n!.claude/skills/\n' >> .gitignore
python3 backlog/tools/check.py
if [[ -f "$DST/.gi" ]]; then mv "$DST/.gi" .gitignore; else rm .gitignore; fi
# v0.10.0: a task reference in AGENTS.md or a skill needs its brief too.
echo 'See T-001.' >> AGENTS.md
{ python3 backlog/tools/check.py 2>&1 || true; } | has "AGENTS.md:.*'T-001' needs the form"
git checkout -q -- AGENTS.md
echo 'See T-001.' >> .agents/skills/own-skill/SKILL.md
{ python3 backlog/tools/check.py 2>&1 || true; } | has "own-skill/SKILL.md:.*'T-001' needs the form"
git checkout -q -- .agents/skills/own-skill/SKILL.md
# v0.12.0: REMOVE-WHEN markers in code: an open task, a fix outside the repo and a declared
# project form pass; a closed task and an unknown form fail; markdown (prose about the forms) never.
printf '# REMOVE-WHEN(T-001): a\n# REMOVE-WHEN(it ships, owner/repo#7): b\n' > tmp_marker.py
git add tmp_marker.py   # tracked files only: git grep
python3 backlog/tools/check.py
# a cp1252 byte or a form feed in a marker's line is no crash, and a four-digit id is an id
printf '# REMOVE-WHEN(T-001): caf\xe9\n# REMOVE-WHEN(T-001): a\fb\n' > tmp_bytes.sh && git add tmp_bytes.sh
python3 backlog/tools/check.py
printf '# REMOVE-WHEN(T-1999): d\n' >> tmp_bytes.sh
{ python3 backlog/tools/check.py 2>&1 || true; } | has "REMOVE-WHEN(T-1999): T-1999 is not an open task"
printf '# REMOVE-WHEN(T-001 (First task)): with its brief\n# REMOVE-WHEN(T-001 (First task) is done, owner/repo#7): e\n' > tmp_bytes.sh
python3 backlog/tools/check.py
printf '# remove-when (T-001): f\n' >> tmp_bytes.sh
{ python3 backlog/tools/check.py 2>&1 || true; } | has "tmp_bytes.sh:3: 'remove-when (': write the marker as REMOVE-WHEN"
git rm -qf tmp_bytes.sh
# a reference with another brief than the task's title is named (a note after the title is fine);
# a ~~~ fence and a double-backtick span are code; one need as a scalar `requires:` passes
mkdir -p doc; printf 'See T-001 (Wrong name) and T-001 (First task, soon).\n\n~~~\nT-001\n~~~\n\nAnd ``T-001`` too.\n' > doc/tmp_ref.md
python3 backlog/tools/check.py > "$DST/.ref" 2>&1 || true
grep -q "doc/tmp_ref.md:1: T-001 (Wrong name): the task's brief is 'First task'" "$DST/.ref"
test "$(grep -c 'doc/tmp_ref.md' "$DST/.ref")" = 1
rm doc/tmp_ref.md "$DST/.ref"
# an indented code block is code, a nested list item is not; a link to a task file is named
printf 'Text.\n\n    T-001 in code\n\n- item\n\n    T-001 in the item\n\nSee [it](../backlog/tasks/t-001%%20-%%20First-task.md).\n' > doc/tmp_ref.md
python3 backlog/tools/check.py > "$DST/.ref" 2>&1 || true
grep -q "doc/tmp_ref.md:7: task reference 'T-001' needs the form" "$DST/.ref"
grep -q "doc/tmp_ref.md:9: link to a task file" "$DST/.ref"
test "$(grep -c 'doc/tmp_ref.md' "$DST/.ref")" = 2
rm doc/tmp_ref.md "$DST/.ref"
# a T-number that is no task id is a product name (T5000, T-5000); an old T001 is named
printf 'Board T5000 and T-5000.\nOld T001.\n' > doc/tmp_ref.md
python3 backlog/tools/check.py > "$DST/.ref" 2>&1 || true
grep -q "doc/tmp_ref.md:2: task reference 'T001' needs the form" "$DST/.ref"
test "$(grep -c 'doc/tmp_ref.md' "$DST/.ref")" = 1
rm doc/tmp_ref.md "$DST/.ref"
# rename_label.py renames a label in config.yml and in every task's labels:, idempotent, and back
cp -r backlog "$DST/.bl"
python3 .agents/tools/rename_label.py agent helper | has '^\[rename_label\] agent -> helper: [1-9]'
grep -q '"helper"' backlog/config.yml && ! grep -q '"agent"' backlog/config.yml
grep -qx '  - helper' backlog/tasks/t-001*.md
python3 .agents/tools/rename_label.py agent helper | has ': 0 file(s)$'
python3 .agents/tools/rename_label.py helper agent >/dev/null
diff -r backlog "$DST/.bl"; rm -rf "$DST/.bl" .agents/tools/__pycache__
# a task whose SECTION markers were edited away is named
G=$(ls backlog/tasks/t-001*.md); cp "$G" "$DST/.t001s"; sed -i '/SECTION:DESCRIPTION:END/d' "$G"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "SECTION:… --> markers are broken"
cp "$DST/.t001s" "$G"
# a title with | or ] keeps its SUMMARY.md row and link; an e.g. does not end the description's sentence
sed -i 's/^title: First task$/title: First | task]/' "$G"
sed -i 's/SECTION:DESCRIPTION:BEGIN -->/SECTION:DESCRIPTION:BEGIN -->\nDo it, e.g. `this` way. Then more./' "$G"
python3 backlog/tools/summary.py
grep -q '\[T-001 (First \\| task\\])\](tasks/' backlog/SUMMARY.md
grep -qF 'Do it, e.g. `this` way. |' backlog/SUMMARY.md
cp "$DST/.t001s" "$G"; rm "$DST/.t001s"; python3 backlog/tools/summary.py
# statuses and labels written as YAML block lists read like flow lists
cp backlog/config.yml "$DST/.cfg"
python3 - <<'EOF2'
import re
p = "backlog/config.yml"
s = open(p).read()
for key in ("statuses", "labels"):
    s = re.sub(rf"(?m)^{key}: \[(.*)\]$", lambda m: f"{key}:\n" + "".join(f"  - {x.strip()}\n" for x in m.group(1).split(",")).rstrip("\n"), s)
open(p, "w").write(s)
EOF2
grep -q '^statuses:$' backlog/config.yml
python3 backlog/tools/check.py; python3 backlog/tools/summary.py
cp "$DST/.cfg" backlog/config.yml; rm "$DST/.cfg"
G=$(ls backlog/tasks/t-001*.md); cp "$G" "$DST/.t001"
python3 - "$G" <<'EOF2'
import sys
s = open(sys.argv[1]).read().replace("\n---\n", '\nrequires: "go: the maintainer says so"\n---\n', 1)
open(sys.argv[1], "w").write(s)
EOF2
if python3 backlog/tools/check.py 2>&1 | grep 'requires: must be'; then exit 1; fi
cp "$DST/.t001" "$G"; rm "$DST/.t001"
printf '# REMOVE-WHEN(soon): c\n' >> tmp_marker.py
{ python3 backlog/tools/check.py 2>&1 || true; } | has "tmp_marker.py:3: unknown REMOVE-WHEN form"
sed -i 's/^remove_when_forms: \[\]$/remove_when_forms: ["soon"]/' backlog/config.yml
python3 backlog/tools/check.py
git add tmp_marker.py backlog/config.yml && python3 backlog/tools/check.py --staged
printf 'REMOVE-WHEN(nonsense)\n' > tmp_marker.md && git add tmp_marker.md && python3 backlog/tools/check.py
printf '# REMOVE-WHEN(T-999): d\n' >> tmp_marker.py
{ python3 backlog/tools/check.py 2>&1 || true; } | has "REMOVE-WHEN(T-999): T-999 is not an open task"
git reset -q -- tmp_marker.py tmp_marker.md && rm tmp_marker.py tmp_marker.md && git checkout -q -- backlog/config.yml
# v0.14.0: a folder with a backlog of its own (a vendored layer, a nested copy) keeps its markers
# out: they name its own tasks and forms.
mkdir -p vendor/layer/backlog && printf 'project_name: "layer"\n' > vendor/layer/backlog/config.yml
printf '# REMOVE-WHEN(T-999): e\n# REMOVE-WHEN(every user moved): f\n' > vendor/layer/tool.sh
git add vendor && python3 backlog/tools/check.py && python3 backlog/tools/check.py --staged
git rm -q --cached vendor/layer/backlog/config.yml
{ python3 backlog/tools/check.py 2>&1 || true; } | has "vendor/layer/tool.sh:1: REMOVE-WHEN(T-999)"
git rm -rq --cached vendor && rm -rf vendor
# A submodule keeps its markers out, also with submodule.recurse=true (git grep then enters it,
# git ls-files does not list its backlog).
S=$(mktemp -d); (cd "$S" && git init -q -b main && mkdir -p backlog && printf 'project_name: "sub"\n' > backlog/config.yml \
    && printf '# REMOVE-WHEN(every user moved): g\n' > tool.sh && git add -A \
    && git -c user.email=t@example.invalid -c user.name=t commit -qm sub)
git -c protocol.file.allow=always submodule add -q "$S" vendor/sub
git config submodule.recurse true
python3 backlog/tools/check.py
python3 backlog/tools/check.py --staged
git config --unset submodule.recurse
git rm -qf vendor/sub && rm -rf .git/modules/vendor "$S" && git checkout -q -- .gitmodules 2>/dev/null || git rm -qf --cached .gitmodules 2>/dev/null; rm -f .gitmodules
# v0.10.0: precommit.sh --all checks the worktree for a gate; another argument exits 2.
bash .agents/tools/precommit.sh --all
rc=0; bash .agents/tools/precommit.sh --bogus 2>/dev/null || rc=$?; test "$rc" = 2
# Without the Backlog.md CLI (CI), check.py skips doctor and still checks the rest.
# python3 alone on PATH: its folder may hold the CLI too (npm -g into /usr/local/bin).
P=$(mktemp -d); ln -s "$(command -v python3)" "$P/python3"
PATH="$P:/usr/bin:/bin" python3 backlog/tools/check.py 2>&1 | has 'doctor skipped'
rm -rf "$P"
# A CLI that does not execute (a glibc binary on musl) skips doctor too, without a finding.
B=$(mktemp -d); printf '#!/bin/sh\necho "Error relocating backlog: symbol not found" >&2; exit 127\n' > "$B/backlog"; chmod +x "$B/backlog"
PATH="$B:$PATH" python3 backlog/tools/check.py 2>&1 | has 'does not run here (Error relocating'
rm -rf "$B"
# An existing AGENTS.md is kept; its skeleton is written beside it.
U=$(mktemp -d)
cd "$U"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
echo "# Ours" > AGENTS.md; git add -A; git commit -qm init
copier copy --trust --defaults --overwrite --vcs-ref HEAD --data project_name=demo "$SRC" . >/dev/null
grep -qx '# Ours' AGENTS.md && test -f .agents/AGENTS.skeleton.md
# An update from the first version refreshes backlog/AGENTS.md, keeps the project's AGENTS.md.
V=$(mktemp -d)
cd "$V"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref v0.1.0 --data project_name=demo "$SRC" . >/dev/null
echo "# Ours" >> AGENTS.md; git add -A; git commit -qm v1
copier update --trust --defaults --vcs-ref HEAD >/dev/null
cmp -s backlog/AGENTS.md "$SRC/template/backlog/AGENTS.md" && tail -1 AGENTS.md | has -x '# Ours'
test ! -e backlog/skills && test "$(ls backlog/milestones | grep -c '^m-5 ')" = 1
test ! -e AGENTS.general.md
# ... and drops the skills under their old names.
test ! -e .agents/skills/port-method && test ! -e .claude/skills/close-session
test -f .agents/skills/copier-agent-workflow-update/SKILL.md
# v0.4.0: the shipped pre-commit hook renders SUMMARY.md into the commit.
N=$(mktemp -d)
cd "$N"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo --data 'skill_dirs=[shared/.agents/skills]' "$SRC" . >/dev/null
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null
test -x .githooks/pre-commit
grep -q '^skill_dirs: \["shared/.agents/skills"\]' backlog/config.yml
git config core.hooksPath .githooks
backlog task create "Hooked task" -m Next -l infra,agent -d "Commit it." --priority medium --plain >/dev/null
python3 backlog/tools/derive.py >/dev/null
# skill_dirs: a vendored layer's skill gets stubs in both places; check.py accepts them.
mkdir -p shared/.agents/skills/shared-skill
printf -- '---\nname: shared-skill\ndescription: A skill of the vendored layer.\n---\n\nBody.\n' > shared/.agents/skills/shared-skill/SKILL.md
python3 backlog/tools/stubs.py >/dev/null
grep -q 'Stub: follow `shared/.agents/skills/shared-skill/SKILL.md`' .agents/skills/shared-skill/SKILL.md
grep -q 'Claude Code stub: follow `shared/.agents/skills/shared-skill/SKILL.md`' .claude/skills/shared-skill/SKILL.md
# A vendored layer's own method skills are never exposed: the project's copy applies.
mkdir -p shared/.agents/skills/copier-agent-workflow-old-skill
printf -- '---\nname: copier-agent-workflow-old-skill\ndescription: x\n---\n\nBody.\n' > shared/.agents/skills/copier-agent-workflow-old-skill/SKILL.md
python3 backlog/tools/stubs.py >/dev/null
test ! -e .agents/skills/copier-agent-workflow-old-skill && test ! -e .claude/skills/copier-agent-workflow-old-skill
rm -r shared/.agents/skills/copier-agent-workflow-old-skill
# A stub whose skill is gone is reported.
mkdir -p .agents/skills/gone && printf -- '---\nname: gone\ndescription: x\n---\n\nStub: follow `shared/.agents/skills/gone/SKILL.md`.\n' > .agents/skills/gone/SKILL.md
{ python3 backlog/tools/check.py 2>&1 || true; } | has 'agents/skills/gone/SKILL.md: entry of a skill that no longer exists'
rm -r .agents/skills/gone
git add -A && git commit -qm "with hook"
git show HEAD:backlog/SUMMARY.md | has 'T-001 (Hooked task)'
python3 backlog/tools/summary.py && python3 backlog/tools/check.py
# v0.18.2: a commit from a temp index read before another commit landed would undo that commit:
# the hook refuses it (stale_index.py), a rebuilt index commits, an undo in the worktree too passes.
printf 'one\n' > shared.txt && git add shared.txt && git commit -qm "shared one"
export GIT_INDEX_FILE="$N/.stale-index"; git read-tree HEAD; printf 'mine\n' > mine.txt; git add mine.txt; unset GIT_INDEX_FILE
printf 'two\n' > shared.txt && git add shared.txt && git commit -qm "the other session"
rc=0; GIT_INDEX_FILE="$N/.stale-index" git commit -qm "stale" 2>"$N/.stale.err" || rc=$?
test "$rc" != 0 && grep -q 'shared.txt: back to its copy before' "$N/.stale.err"
test "$(git show HEAD:shared.txt)" = two
export GIT_INDEX_FILE="$N/.stale-index"; git read-tree HEAD; git add mine.txt; git commit -qm "fresh"; unset GIT_INDEX_FILE
git reset -q; test "$(git show HEAD:shared.txt)" = two && git show HEAD:mine.txt | has -x mine
# An undo made in the worktree too is deliberate: it commits.
printf 'one\n' > shared.txt && git add shared.txt && git commit -qm "deliberate undo"
# A submodule pointer another session moved is covered too (its commit is not in this store).
SM=$(mktemp -d); git init -q -b main "$SM"; git -C "$SM" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m p1
git -c protocol.file.allow=always submodule --quiet add "$SM" sublayer && git commit -qm "sublayer at p1"
export GIT_INDEX_FILE="$N/.stale-index"; git read-tree HEAD; printf 'mine2\n' > mine2.txt; git add mine2.txt; unset GIT_INDEX_FILE
git -C sublayer -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m p2
git add sublayer && git commit -qm "the other session bumps sublayer"
rc=0; GIT_INDEX_FILE="$N/.stale-index" git commit -qm "stale pointer" 2>"$N/.stale.err" || rc=$?
test "$rc" != 0 && grep -q 'sublayer: back to its copy before' "$N/.stale.err"
git rm -q -f sublayer && rm -f mine2.txt && git commit -qm "sublayer gone"; rm -rf "$SM" .git/modules/sublayer
rm -f "$N/.stale-index" "$N/.stale.err"
# v0.29.0: commit.py commits only its paths under the commit lock, waits while another holds it,
# appends a log line once, commits a blob as a path, and commits nothing when the hook fails.
printf 'a\n' > c1.txt; printf 'other\n' > c2.txt; printf 'log\n' > log.md; git add log.md && git commit -qm "log"
python3 .agents/tools/commit.py -m "c1 only" -- c1.txt >"$N/.commit.out" 2>&1
grep -q 'c1 only' "$N/.commit.out" && test "$(wc -l < "$N/.commit.out")" -le 4   # v0.29.3: a passed hook is quiet
test "$(git show --name-only --format= HEAD | grep -v SUMMARY)" = c1.txt && test -z "$(git diff --cached --name-only)"
python3 -c 'import fcntl,sys,time; f=open(sys.argv[1],"a+"); fcntl.flock(f,fcntl.LOCK_EX); f.truncate(0); f.write("pid test: holder\n"); f.flush(); time.sleep(3)' \
    "$(git rev-parse --git-common-dir)/agent-commit.lock" &
sleep 1
python3 .agents/tools/commit.py -m "after the lock" --append log.md "line one" -- c2.txt 2>"$N/.commit.err" >/dev/null
wait
grep -q 'waiting for the commit lock, held by: pid test: holder' "$N/.commit.err"
test "$(git log -1 --format=%s)" = "after the lock" && git show HEAD:log.md | has -x 'line one'
test "$(grep -c 'line one' log.md)" = 1 && test "$(git show HEAD:log.md | wc -l)" = 2
printf 'mine\n' > blob.txt; git show HEAD:c1.txt > "$N/.c1"; printf 'mine too\n' >> "$N/.c1"; printf 'theirs\n' >> c1.txt
python3 .agents/tools/commit.py -m "blob" --blob c1.txt "$N/.c1" -- blob.txt >/dev/null
git show HEAD:c1.txt | has -x 'mine too' && ! git show HEAD:c1.txt | grep -q theirs && grep -q theirs c1.txt
git checkout -q -- c1.txt
backlog task create "Bad ref" -m Next -l infra,agent -d "See T-001 here." --priority medium --plain >/dev/null
python3 backlog/tools/derive.py >/dev/null
H=$(git rev-parse HEAD); rc=0; python3 .agents/tools/commit.py -m "bad" -- backlog >/dev/null 2>"$N/.commit.err" || rc=$?
test "$rc" = 1 && test "$(git rev-parse HEAD)" = "$H" && grep -q 'nothing committed' "$N/.commit.err"
rm -f "$N/.commit.err" "$N/.c1" backlog/tasks/t-002*; git rm -q -f c1.txt c2.txt blob.txt log.md && git commit -qm "commit.py test files gone"
# v0.16.0: the pre-push hook checks the pushed tip in a temporary worktree: a commit made around
# the pre-commit hook that breaks a check is refused, a checked one goes out.
R=$(mktemp -d); git init -q --bare "$R"; git remote add origin "$R"
test -x .githooks/pre-push
git push -q origin main
printf '# REMOVE-WHEN(T-999): gone\n' > unchecked.sh
git add unchecked.sh && git commit -qm "around the hook" --no-verify
rc=0; git push -q origin main 2>/dev/null || rc=$?; test "$rc" != 0
test "$(git rev-parse origin/main)" != "$(git rev-parse HEAD)"
test "$(git worktree list | wc -l)" = 1
git rm -q unchecked.sh && git commit -qm "checked"
git push -q origin main && test "$(git rev-parse origin/main)" = "$(git rev-parse HEAD)"
# a tag on a commit the remote has (here the one made around the hook) pushes without a check
git tag old-tag HEAD~1; out=$(git push origin old-tag 2>&1); [[ $out == *'already - nothing new to check'* ]]
git tag -d old-tag >/dev/null
git remote remove origin; rm -rf "$R"
# v0.16.1: the pre-push check checks out submodules at the pushed pointers: the stubs of a
# skill_dirs skill in a layer vendored as a submodule are not stale there.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always   # local-path submodules
L=$(mktemp -d); (cd "$L" && git init -q -b main && mkdir -p .agents/skills/layer-skill \
    && printf -- '---\nname: layer-skill\ndescription: A skill of a submodule layer.\n---\n\nBody.\n' > .agents/skills/layer-skill/SKILL.md \
    && git add -A && git -c user.email=t@example.invalid -c user.name=t commit -qm layer)
M=$(mktemp -d); R2=$(mktemp -d); git init -q --bare "$R2"
(cd "$M" && git init -q -b main && git config user.email test@example.invalid && git config user.name test \
    && copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo --data 'skill_dirs=[layer/.agents/skills]' "$SRC" . >/dev/null \
    && python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null \
    && git config core.hooksPath .githooks && git submodule add -q "$L" layer && python3 backlog/tools/stubs.py >/dev/null \
    && test -f .agents/skills/layer-skill/SKILL.md && git add -A && git commit -qm "layer as submodule" \
    && git remote add origin "$R2" && git push -q origin main \
    && test "$(git rev-parse origin/main)" = "$(git rev-parse HEAD)")
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; rm -rf "$L" "$M" "$R2"
# A nested copy (a vendored layer on the method) checks itself from any directory.
mkdir -p "$N/shared" && cd "$N/shared"
copier copy --trust --defaults --vcs-ref HEAD --data project_name=shared "$SRC" . >/dev/null
python3 .agents/tools/mcp.py >/dev/null
backlog task create "Shared task" -m Next -l infra,agent -d "In the nested copy." --priority medium --plain >/dev/null
cd "$N"
python3 shared/backlog/tools/stubs.py >/dev/null
python3 shared/backlog/tools/derive.py >/dev/null
python3 shared/backlog/tools/summary.py
python3 shared/backlog/tools/check.py
git add shared && python3 shared/backlog/tools/summary.py --staged && python3 shared/backlog/tools/check.py --staged
git diff --cached --name-only | has -x 'shared/backlog/SUMMARY.md'
python3 backlog/tools/check.py --staged
git reset -q
# v0.6.0 nested_copies: the nested copy renders no agent files; the root runs its checks,
# serves its wiki, ignores its files in the wiki check
test ! -e shared/.mcp.json
sed -i 's/^nested_copies: .*/nested_copies: ["shared"]/' backlog/config.yml
test "$(python3 backlog/tools/backlog_files.py nested)" = shared
mkdir -p shared/.wiki/wiki
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null
grep -q '"llmwiki-shared"' .mcp.json && grep -q 'mcp__llmwiki-shared__wiki_read_page' .claude/settings.json
python3 backlog/tools/check.py
git add -A && bash .agents/tools/precommit.sh && git commit -qm nested --no-verify
# v0.8.2: a commit from a linked worktree (git exports GIT_DIR to its hooks) checks the nested
# copy in its own folder (it read the root's staged config.yml)
WT=$(mktemp -d); git worktree add -q --detach "$WT/wt" HEAD
(cd "$WT/wt" && python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null && echo x > note.txt && git add note.txt && git commit -qm "from a worktree")
git worktree remove --force "$WT/wt"; rm -rf "$WT"
cp shared/backlog/tasks/t-001*.md "$N/t.bak"
sed -i 's/^status: .*/status: Bogus/' shared/backlog/tasks/t-001*.md
{ python3 backlog/tools/check.py 2>&1 || true; } | has '^shared: '
git add -A; if bash .agents/tools/precommit.sh >/dev/null 2>&1; then exit 1; fi
cp "$N/t.bak" shared/backlog/tasks/t-001*.md && git add -A && git reset -q
sed -i 's/^nested_copies: .*/nested_copies: ["nowhere"]/' backlog/config.yml
{ python3 backlog/tools/check.py 2>&1 || true; } | has 'nested_copies: nowhere holds no copy'
sed -i 's/^nested_copies: .*/nested_copies: ["shared"]/' backlog/config.yml
# v0.6.0: a hook recorded without the executable bit (core.fileMode=false) fails check.py
git update-index --chmod=-x .githooks/pre-commit
{ python3 backlog/tools/check.py 2>&1 || true; } | has '.githooks/pre-commit: not executable in git'
git update-index --chmod=+x .githooks/pre-commit
python3 backlog/tools/check.py
# v0.7.1: setup.sh stages the bit alone, never the file's unstaged edits (another session's)
git update-index --chmod=-x .githooks/pre-commit; blob=$(git rev-parse :.githooks/pre-commit)
echo '# unstaged edit' >> .githooks/pre-commit
( source <(sed -n '/^ensure_exec_bits()/,/^}/p' .agents/tools/setup.sh); ensure_exec_bits >/dev/null )
# v0.29.2: setup.sh sets gc.auto low (loose objects are slow to read on a 9p mount); a project's own value stays
( source <(sed -n '/^ensure_git_gc()/,/^}/p' .agents/tools/setup.sh); ensure_git_gc >/dev/null ) && test "$(git config gc.auto)" = 500
git config gc.auto 42; ( source <(sed -n '/^ensure_git_gc()/,/^}/p' .agents/tools/setup.sh); ensure_git_gc >/dev/null ) && test "$(git config gc.auto)" = 42
git config --unset gc.auto
# setup.sh trusts a clone another user owns before its git steps: in a container through sudo, else a warning;
# a trusted one is left alone (GIT_TEST_ASSUME_DIFFERENT_OWNER: git's own switch for this case)
test "$(grep -n -m1 -x 'ensure_git_trust' .agents/tools/setup.sh | cut -d: -f1)" -lt "$(grep -n -m1 -x 'ensure_githooks' .agents/tools/setup.sh | cut -d: -f1)"
( source <(sed -n '/^RERUN=/p; /^ensure_git_trust()/,/^}/p' .agents/tools/setup.sh)
  export HOME=$(mktemp -d) GIT_CONFIG_SYSTEM=$(mktemp); top=$(git rev-parse --show-toplevel)
  sudo() { test "$1" = -n && shift && "$@"; }
  in_container() { true; }
  test -z "$(ensure_git_trust 2>&1)"
  export GIT_TEST_ASSUME_DIFFERENT_OWNER=1
  in_container() { false; }
  ensure_git_trust 2>&1 | has 'WARNING: git refuses'; test ! -s "$GIT_CONFIG_SYSTEM"
  in_container() { true; }
  ensure_git_trust | has 'trusted in git'
  test "$(git config --system --get-all safe.directory)" = "$top"
  git rev-parse --git-dir >/dev/null; test -z "$(ensure_git_trust 2>&1)" )
# v0.29.5: setup.sh hands Docker's root-owned mount parents back before any install writes below them
test "$(grep -n -m1 -x 'fix_mount_parents' .agents/tools/setup.sh | cut -d: -f1)" -lt "$(grep -n -m1 -x 'ensure_uv' .agents/tools/setup.sh | cut -d: -f1)"
( source <(sed -n '/^fix_mount_parents()/,/^}/p' .agents/tools/setup.sh); HOME=$(mktemp -d); fix_mount_parents ) | { ! grep -q WARNING; }
test "$(git ls-files -s .githooks/pre-commit | cut -c1-6)" = 100755 && test "$(git rev-parse :.githooks/pre-commit)" = "$blob"
sed -i '$d' .githooks/pre-commit
# v0.16.5: no chmod on a file already executable (root-owned 777 files of a Windows clone); a chmod that
# fails says so in one line instead of chmod's own error
( source <(sed -n '/^ensure_exec_bits()/,/^}/p' .agents/tools/setup.sh)
  chmod() { echo called >> "$N/chmod.log"; return 1; }
  rm -f "$N/chmod.log"; out=$(ensure_exec_bits 2>&1); test ! -e "$N/chmod.log" && test -z "$out"
  command chmod -x .agents/tools/mcp.py; out=$(ensure_exec_bits 2>&1)
  [[ $out == '[githooks] cannot set +x on .agents/tools/mcp.py (not its owner?)' ]]
  command chmod +x .agents/tools/mcp.py )
# v0.9.2: a tool not installed at the end of setup.sh is MISSING (exit code 1); an installed one whose
# update failed only warns
( source <(sed -n '/^RERUN=/,/^}/p; /^current()/,/^}/p' .agents/tools/setup.sh)
  failed nosuchtool nosuchtool-cmd "install failed" 2>/dev/null
  failed git git "update failed" 2>/dev/null
  current othertool "" "" 2>/dev/null
  current git 2.0 "" >/dev/null
  test "${MISSING[*]}" = "nosuchtool othertool" )
# PDF tools: no apt-get and no pip makes poppler and pymupdf MISSING; pdftotext on PATH is left alone
( source <(sed -n '/^RERUN=/,/^}/p; /^ensure_pdf_tools()/,/^}/p' .agents/tools/setup.sh)
  B=$(mktemp -d)
  printf '#!/bin/sh\nexit 1\n' > "$B/python3"; chmod +x "$B/python3"
  PATH="$B" ensure_pdf_tools 2>/dev/null
  test "${MISSING[*]}" = "poppler pymupdf"
  MISSING=(); printf '#!/bin/sh\n' > "$B/pdftotext"; chmod +x "$B/pdftotext"
  printf '#!/bin/sh\n[ "$2" = pip ] && exit 1; echo 1.0\n' > "$B/python3"
  out=$(PATH="$B" ensure_pdf_tools 2>&1)
  test "${#MISSING[@]}" = 0 && has '1.0 stays' <<<"$out" && has '\[poppler\] installed' <<<"$out"
  # an externally managed Python (PEP 668): pip gets --break-system-packages; elsewhere it does not
  printf '#!/bin/sh\ncase "$*" in *EXTERNALLY-MANAGED*) exit 0;; "-m pip"*) echo "$*" > "%s/pip.args";; *) echo 2.3;; esac\n' "$B" > "$B/python3"
  out=$(PATH="$B" ensure_pdf_tools 2>&1)
  test "${#MISSING[@]}" = 0 && has '\[pymupdf\] 2.3' <<<"$out" && has -- '--user --break-system-packages' < "$B/pip.args"
  printf '#!/bin/sh\ncase "$*" in *EXTERNALLY-MANAGED*) exit 1;; "-m pip"*) echo "$*" > "%s/pip.args";; *) echo 2.3;; esac\n' "$B" > "$B/python3"
  PATH="$B" ensure_pdf_tools >/dev/null 2>&1
  ! grep -q -- --break-system-packages "$B/pip.args" )
# Wiki check: a named folder covers its direct files only; the method's own files never warn.
mkdir -p .wiki/wiki/concepts src/deep
printf -- '---\ntitle: X\ntype: concept\n---\nSee `src/` and `backlog/`.\n' > .wiki/wiki/concepts/x.md
echo a > src/a.txt; echo b > src/deep/b.txt; git add .wiki src && git commit -qm wiki --no-verify
echo a2 > src/a.txt; git add src/a.txt
python3 .wiki/tools/check.py --staged 2>&1 | has 'src/a.txt changed'
git reset -q; echo b2 > src/deep/b.txt; git add src/deep/b.txt
out=$(python3 .wiki/tools/check.py --staged 2>&1); [[ $out != *'changed and no .wiki page'* ]]
git reset -q; python3 backlog/tools/summary.py; git add backlog
test -z "$(python3 .wiki/tools/check.py --staged 2>&1)"
git reset -q
printf -- '---\ntitle: Y\ntype: concept\n---\nSee `shared/notes/`.\n' > .wiki/wiki/concepts/y.md
mkdir -p shared/notes && echo n > shared/notes/n.txt && git add .wiki shared/notes && git commit -qm y --no-verify
echo n2 > shared/notes/n.txt && git add shared/notes
test -z "$(python3 .wiki/tools/check.py --staged 2>&1)"
git reset -q
# a change of line endings alone (renormalization) does not warn; a real change still does
printf 'c\r\n' > src/c.txt && git add src/c.txt && git commit -qm crlf --no-verify
printf 'c\n' > src/c.txt && git add src/c.txt
test -z "$(python3 .wiki/tools/check.py --staged 2>&1)"
printf 'c2\n' > src/c.txt && git add src/c.txt
python3 .wiki/tools/check.py --staged 2>&1 | has 'src/c.txt changed and no .wiki page'
git reset -q
# a staged rename or removal of a named file warns too, under its old name; the page staged with it does not
git mv src/c.txt src/c2.txt
python3 .wiki/tools/check.py --staged 2>&1 | has 'src/c.txt removed and no .wiki page is staged'
echo 'Renamed.' >> .wiki/wiki/concepts/x.md; git add .wiki
test -z "$(python3 .wiki/tools/check.py --staged 2>&1)"
git reset -q -- .wiki; git checkout -q -- .wiki; git mv src/c2.txt src/c.txt; git reset -q
# v0.16.14: a named path git deleted is removed; one still on disk (now gitignored) is not
printf -- '---\ntitle: Z\ntype: concept\n---\nSee `src/gone.txt` and `src/local.txt`.\n' > .wiki/wiki/concepts/z.md
echo g > src/gone.txt; echo l > src/local.txt; git add .wiki src && git commit -qm z --no-verify
git rm -q src/gone.txt; git rm -q --cached src/local.txt; git commit -qm untrack --no-verify
out=$(python3 .wiki/tools/check.py); [[ $out == *'names removed paths: src/gone.txt' ]]
# a renamed file, a removed folder and a root-level file count too, a removed root file whose name a
# subfolder still tracks does not; a quoted source_path and a non-ASCII doc name give the staged warning
printf -- '---\ntitle: Y\ntype: concept\n---\nSee `src/ren.txt`, `src/olddir/` and `rootfile.txt`; `olddir` and `src` are words; `ci.yml` lives in src.\n' > .wiki/wiki/concepts/y.md
mkdir -p src/olddir; echo r > src/ren.txt; echo o > src/olddir/o.txt; echo t > rootfile.txt; echo c > ci.yml; echo c > src/ci.yml
git add .wiki src rootfile.txt ci.yml && git commit -qm y --no-verify
git mv src/ren.txt src/ren2.txt; git rm -qr src/olddir; git rm -q rootfile.txt ci.yml; git commit -qm gone2 --no-verify
out=$(python3 .wiki/tools/check.py | grep 'concepts/y.md'); [[ $out == *'names removed paths: rootfile.txt, src/olddir, src/ren.txt' ]] && [[ $out != *ci.yml* ]]
mkdir -p doc; echo a > 'doc/Über.md'; mkdir -p .wiki/wiki/sources
printf -- '---\ntitle: U\ntype: source\nsource_path: "../doc/Über.md"\n---\nSummary.\n' > .wiki/wiki/sources/u.md
git add doc .wiki && git commit -qm u --no-verify
echo b >> 'doc/Über.md'; git add doc
python3 .wiki/tools/check.py --staged 2>&1 | has 'doc/Über.md changed, .wiki/wiki/sources/u.md not staged'
git reset -q; git checkout -q -- doc; git rm -q 'doc/Über.md' .wiki/wiki/sources/u.md .wiki/wiki/concepts/y.md; git commit -qm cleanup --no-verify
[[ $out != *local.txt* ]]
rm -f src/local.txt .wiki/wiki/concepts/z.md; git add -A .wiki && git commit -qm z-gone --no-verify
# a host without a working python3 (Windows Store alias): the hook skips with a warning, exit 0
P=$(mktemp -d) && printf '#!/bin/sh\necho "Python was not found" >&2\nexit 9009\n' > "$P/python3" && chmod +x "$P/python3"
out=$(PATH="$P:$PATH" bash .agents/tools/precommit.sh 2>&1) && [[ $out == *'no working python3'* ]]
rm -rf "$P"
grep -q 'eol=lf' .wiki/tools/.gitattributes
grep -qx '\* text=auto eol=lf' .gitattributes
# v0.5.0: skills in .agents/skills only; Claude entries; Recurring; toolchain, MCP, devcontainer.
W=$(mktemp -d)
cd "$W"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo \
    --data 'agents=[claude-code, codex, cursor]' --data devcontainer=true "$SRC" . >/dev/null
test ! -e backlog/skills
for s in copier-agent-workflow-close-session copier-agent-workflow-backlog-housekeeping; do
    test "$(python3 -c "import sys; sys.path.insert(0, 'backlog/tools'); import backlog_files as bf; print('stub' if bf.is_stub(open('.agents/skills/$s/SKILL.md').read()) else 'real')")" = real
    grep -q "Claude Code stub: follow \`.agents/skills/$s/SKILL.md\`" .claude/skills/$s/SKILL.md
done
test -f backlog/recurring/README.md
grep -q '"recurring"' backlog/config.yml
bash -n .agents/tools/setup.sh && bash -n .githooks/pre-commit && bash -n .agents/tools/precommit.sh
bash -n .githooks/pre-push && bash -n .agents/tools/prepush.sh && grep -qx 'bash .agents/tools/prepush.sh "$@"' .githooks/pre-push
grep -qx 'bash .agents/tools/precommit.sh' .githooks/pre-commit
grep -q '^check_path$' .agents/tools/setup.sh
grep -q '^ensure_pdf_tools$' .agents/tools/setup.sh
if grep -nE '_VERSION=|two weeks' .agents/tools/setup.sh; then exit 1; fi
grep -q '^AGENTS="claude-code codex cursor"' .agents/tools/setup.sh
backlog task create "Weekly review" -m Recurring -l infra,agent --due-date 2030-01-01 -d "Run it." --plain >/dev/null
python3 backlog/tools/derive.py >/dev/null
grep -q '^  - recurring$' "backlog/tasks/t-001 - Weekly-review.md"
sed -i '/^  - recurring$/d' "backlog/tasks/t-001 - Weekly-review.md"
{ python3 backlog/tools/check.py 2>&1 || true; } | has "label 'recurring' goes on exactly"
python3 backlog/tools/derive.py >/dev/null
python3 .agents/tools/mcp.py >/dev/null
grep -q '"llmwiki"' .mcp.json && grep -q '"llmwiki"' .cursor/mcp.json && grep -q '^mcp_servers."llmwiki".command = "llmwiki-mcp"' .codex/config.toml
grep -q 'mcp__llmwiki__wiki_read_page' .claude/settings.json
python3 .agents/tools/mcp.py --check
python3 .agents/tools/guard.py --write >/dev/null && python3 .agents/tools/guard.py --check
python3 backlog/tools/summary.py && python3 backlog/tools/check.py
test -f .devcontainer/Dockerfile && test ! -e .vscode/extensions.json
# v0.8.0: the image's Python and Node come from the answers; gh's login lives in the mount
grep -q '^ARG PYTHON_VERSION=3.15$' .devcontainer/Dockerfile && grep -q '^ARG NODE_VERSION=26$' .devcontainer/Dockerfile
grep -q '"GH_CONFIG_DIR": "/home/user/.claude/gh-devcontainer"' .devcontainer/devcontainer.json
grep -q '"postAttachCommand": "git config --global --unset-all safe.directory' .devcontainer/devcontainer.json
# v0.8.3: it drops drive-letter and UNC (%(prefix)//server) entries, keeps Linux paths;
# v0.18.5: and adds the workspace folder once (a root-owned bind mount), also with no entry at all
GH=$(mktemp -d); printf '[safe]\n\tdirectory = C:/x\n\tdirectory = %%(prefix)///srv/share/y\n\tdirectory = /workspaces/z\n' > "$GH/.gitconfig"
CMD=$(python3 -c 'import json, re; print(json.loads(re.search(r"\"postAttachCommand\": (\".*\"),$", open(".devcontainer/devcontainer.json").read(), re.M).group(1)).replace("${containerWorkspaceFolder}", "/workspaces/w"))')
HOME=$GH sh -c "$CMD" && HOME=$GH sh -c "$CMD"
test "$(HOME=$GH git config --global --get-all safe.directory | tr '\n' ' ')" = "/workspaces/z /workspaces/w "
rm "$GH/.gitconfig"; HOME=$GH sh -c "$CMD"
test "$(HOME=$GH git config --global --get-all safe.directory)" = /workspaces/w; rm -rf "$GH"
grep -q '"waitFor": "postStartCommand"' .devcontainer/devcontainer.json && grep -q 'openai.chatgpt' .devcontainer/devcontainer.json && grep -q '/.codex,target=/home/user/.codex' .devcontainer/devcontainer.json
# v0.5.2: initializeCommand holds no double quote (cmd.exe gets them as \"); init-host.sh creates the homes
if grep '"initializeCommand"' .devcontainer/devcontainer.json | sed 's/^ *"initializeCommand": "//; s/",$//' | has '"'; then exit 1; fi
FH=$(mktemp -d)/"fake home"; HOME=$FH sh .agents/tools/init-host.sh >/dev/null
test -d "$FH/.claude" && test -d "$FH/.codex" && test -d "$FH/.cursor"
test -z "$(HOME=$FH sh .agents/tools/init-host.sh)"
# a mount source that exists as a file stays a file, and the sources after it are still created
rm -rf "$FH/.codex" "$FH/.cursor"; touch "$FH/.codex"
HOME=$FH sh .agents/tools/init-host.sh | has 'created .*/\.cursor$'
test -f "$FH/.codex"; rm "$FH/.codex"; HOME=$FH sh .agents/tools/init-host.sh >/dev/null
# v0.5.4: a ${localEnv:...} source in another form is named, not silently skipped
cp .devcontainer/devcontainer.json "$FH/dc.json"
sed -i 's#"mounts": \[#&\n        "source=${localEnv:USERPROFILE}\\\\.other,target=/x,type=bind",#' .devcontainer/devcontainer.json
HOME=$FH sh .agents/tools/init-host.sh 2>&1 >/dev/null | has 'WARNING: source=${localEnv:USERPROFILE}.*is not created'
cp "$FH/dc.json" .devcontainer/devcontainer.json; rm -rf "$(dirname "$FH")"
# v0.17.0: devcontainer.json is merged from base.jsonc, the layers in project.jsonc "layers", project.jsonc
grep -q '^// GENERATED by .agents/tools/devcontainer.py' .devcontainer/devcontainer.json
python3 .agents/tools/devcontainer.py --check
cat > .devcontainer/layer-a.jsonc <<'JSONC'
// a vendored layer
{
    "mounts": ["type=tmpfs,target=/x"],   // appended
    "containerEnv": { "A": "1", },
    "initializeCommand": "echo a",
    "postStartCommand": "bash a.sh",
    "replace": { "postCreateCommand": "bash a-setup.sh" },
    "workspaceFolder": "/w/a",
}
JSONC
dc() { python3 -c 'import json, sys; t = open(".devcontainer/devcontainer.json").read(); d = json.loads("\n".join(l for l in t.splitlines() if not l.startswith("//"))); print(eval(sys.argv[1]))' "$1"; }
# an unlisted layer file is an error, also in --task mode the file stays as it was
{ python3 .agents/tools/devcontainer.py 2>&1 || true; } | has 'layer-a.jsonc: a layer file not in'
python3 .agents/tools/devcontainer.py --task 2>/dev/null
sed -i 's#"layers": \[\]#"layers": [".devcontainer/layer-a.jsonc", ".devcontainer/layer-b.jsonc"]#' .devcontainer/project.jsonc
{ python3 .agents/tools/devcontainer.py 2>&1 || true; } | has 'layer .devcontainer/layer-b.jsonc does not exist'
printf '{ "workspaceFolder": "/w/b", "postStartCommand": "bash b.sh", "mounts": ["type=tmpfs,target=/x"] }\n' > .devcontainer/layer-b.jsonc
{ python3 .agents/tools/devcontainer.py --check 2>&1 || true; } | has 'differs from its render'
python3 .agents/tools/devcontainer.py >/dev/null
test "$(dc 'd["workspaceFolder"]')" = /w/b
test "$(dc 'd["postStartCommand"]')" = "bash .agents/tools/setup.sh; bash a.sh; bash b.sh"
test "$(dc 'd["postCreateCommand"]')" = "bash a-setup.sh"
dc 'd["initializeCommand"]' | has 'init-host.sh && echo a$'
test "$(dc 'd["mounts"].count("type=tmpfs,target=/x")')" = 1
test "$(dc 'd["containerEnv"]["A"]')" = 1 && test "$(dc 'd["containerEnv"]["CLAUDE_CONFIG_DIR"]')" = /home/user/.claude
grep -q 'Merged from, in this order: .devcontainer/base.jsonc, .devcontainer/layer-a.jsonc, .devcontainer/layer-b.jsonc, .devcontainer/project.jsonc' .devcontainer/devcontainer.json
printf '{ "mounts": {"x": 1} }\n' > .devcontainer/layer-b.jsonc
{ python3 .agents/tools/devcontainer.py 2>&1 || true; } | has 'mounts is a map, the layers before made it a list'
printf '{ "layers": [] }\n' > .devcontainer/layer-b.jsonc
{ python3 .agents/tools/devcontainer.py 2>&1 || true; } | has 'only .devcontainer/project.jsonc lists layers'
rm .devcontainer/layer-a.jsonc .devcontainer/layer-b.jsonc
sed -i 's#"layers": \[.*\]#"layers": []#' .devcontainer/project.jsonc
sed -i 's#^    "layers": \[\],#&\n    "containerEnv": { "MINE": "1" },#' .devcontainer/project.jsonc
python3 .agents/tools/devcontainer.py >/dev/null && test "$(dc 'd["containerEnv"]["MINE"]')" = 1
# --project <dir>: a repository without a copy (a hub) renders its devcontainer.json on this copy's base
H=$(mktemp -d); mkdir -p "$H/.devcontainer" "$H/sub"; cp -r . "$H/sub/" 2>/dev/null || true
printf '{ "layers": [".devcontainer/hub.jsonc"] }\n' > "$H/.devcontainer/project.jsonc"
printf '{ "replace": { "workspaceFolder": "/w/sub" } }\n' > "$H/.devcontainer/hub.jsonc"
(cd "$H/sub" && python3 .agents/tools/devcontainer.py --project .. | has 'wrote .devcontainer/devcontainer.json')
grep -q 'Merged from, in this order: sub/.devcontainer/base.jsonc, .devcontainer/hub.jsonc, .devcontainer/project.jsonc' "$H/.devcontainer/devcontainer.json"
grep -q 'then: python3 sub/.agents/tools/devcontainer.py --project .' "$H/.devcontainer/devcontainer.json"
grep -q '"workspaceFolder": "/w/sub"' "$H/.devcontainer/devcontainer.json" && grep -q '"CLAUDE_CONFIG_DIR"' "$H/.devcontainer/devcontainer.json"
(cd "$H" && python3 sub/.agents/tools/devcontainer.py --check --project .)
rc=0; python3 .agents/tools/devcontainer.py --project 2>/dev/null || rc=$?; test "$rc" = 2
rm -rf "$H"
# copier update keeps project.jsonc and renders again; a devcontainer.json without the header is never overwritten
git add -A && git commit -qm v5 --no-verify
copier copy --trust --defaults --overwrite --vcs-ref HEAD --data project_name=demo \
    --data 'agents=[claude-code, codex, cursor]' --data devcontainer=true "$SRC" . >/dev/null
grep -q '"MINE": "1"' .devcontainer/project.jsonc && test "$(dc 'd["containerEnv"]["MINE"]')" = 1
python3 .agents/tools/devcontainer.py --check
sed -i '1d' .devcontainer/devcontainer.json && echo '// edited by the project' >> .devcontainer/devcontainer.json
copier copy --trust --defaults --overwrite --vcs-ref HEAD --data project_name=demo \
    --data 'agents=[claude-code, codex, cursor]' --data devcontainer=true "$SRC" . 2>"$W/task.err" >/dev/null
grep -q 'was not generated (no header) - not overwritten' "$W/task.err"
grep -q '^// edited by the project' .devcontainer/devcontainer.json
if python3 .agents/tools/devcontainer.py --check 2>/dev/null; then exit 1; fi
git checkout -q -- .devcontainer/devcontainer.json
# v0.17.0: cline is an agents choice: base layer mounts and env, its hook, its per-user MCP file, cline.py
C=$(mktemp -d); (cd "$C" && git init -q -b main && copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo \
    --data 'agents=[claude-code, cline]' --data devcontainer=true "$SRC" . >/dev/null 2>&1)
grep -q '/.cline/devcontainer/shared,target=/home/user/.cline-shared,type=bind' "$C/.devcontainer/devcontainer.json"
grep -q '/.cline/devcontainer/chat,target=/home/user/.vscode-server/data/User/globalStorage/saoudrizwan.claude-dev' "$C/.devcontainer/devcontainer.json"
grep -q '"CLINE_PROVIDER_SETTINGS_PATH": "/home/user/.cline-shared/providers.json"' "$C/.devcontainer/devcontainer.json"
grep -q '"saoudrizwan.claude-dev"' "$C/.devcontainer/devcontainer.json"; if grep -q 'saoudrizwan.claude-dev"' .devcontainer/devcontainer.json; then exit 1; fi
if python3 "$C/.agents/tools/guard.py" --check 2>/dev/null; then exit 1; fi
python3 "$C/.agents/tools/guard.py" --write >/dev/null && test -x "$C/.clinerules/hooks/PreToolUse"
python3 "$C/.agents/tools/guard.py" --check
chmod -x "$C/.clinerules/hooks/PreToolUse"; if python3 "$C/.agents/tools/guard.py" --check 2>/dev/null; then exit 1; fi
python3 "$C/.agents/tools/guard.py" --write >/dev/null && test -x "$C/.clinerules/hooks/PreToolUse"
mkdir -p "$C/.agents/guards"; printf 'def check(call):\n    return "no" if "secret" in call.paths() else None\n' > "$C/.agents/guards/t.py"
echo '{"preToolUse": {"toolName": "read_file", "parameters": {"path": "secret"}}}' | "$C/.clinerules/hooks/PreToolUse" | has '"cancel": true'
echo '{"preToolUse": {"toolName": "read_file", "parameters": {"path": "open"}}}' | "$C/.clinerules/hooks/PreToolUse" | has '"cancel": false'
rm "$C/.agents/guards/t.py"
CH=$(mktemp -d); mkdir -p "$CH/.cline/data/settings" "$CH/shared"
echo '{"mcpServers": {"own": {"command": "x"}, "llmwiki": {"command": "old"}}}' > "$CH/.cline/data/settings/cline_mcp_settings.json"
HOME=$CH python3 "$C/.agents/tools/mcp.py" >/dev/null
python3 - "$CH/.cline/data/settings/cline_mcp_settings.json" "$C" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))["mcpServers"]
assert d["own"] == {"command": "x"} and d["llmwiki"]["command"] == "llmwiki-mcp", d
assert d["llmwiki"]["args"] == [sys.argv[2] + "/.wiki"] and "readOnlyTools" not in d["llmwiki"], d
PY
test -f "$CH/.cline/data/settings/cline_mcp_settings.json.bak"
HOME=$CH python3 "$C/.agents/tools/mcp.py" --check
# the per-user file saved by the agent in another layout is no change: not rewritten, and the
# backup still holds the user's original; a nested copy's wiki path is absolute there
python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); open(sys.argv[1], "w").write(json.dumps(d, indent=4))' "$CH/.cline/data/settings/cline_mcp_settings.json"
test -z "$(HOME=$CH python3 "$C/.agents/tools/mcp.py")"
grep -q '"command": "old"' "$CH/.cline/data/settings/cline_mcp_settings.json.bak"
mkdir -p "$C/sub/proj/.wiki/wiki" && sed -i 's|^nested_copies: .*|nested_copies: ["sub/proj"]|' "$C/backlog/config.yml"
HOME=$CH python3 "$C/.agents/tools/mcp.py" >/dev/null
grep -q "\"$C/sub/proj/.wiki\"" "$CH/.cline/data/settings/cline_mcp_settings.json"
grep -q '"command": "old"' "$CH/.cline/data/settings/cline_mcp_settings.json.bak"
rm -r "$C/sub" && sed -i 's|^nested_copies: .*|nested_copies: []|' "$C/backlog/config.yml"
python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); del d["mcpServers"]["llmwiki-proj"]; open(sys.argv[1], "w").write(json.dumps(d, indent=2) + "\n")' "$CH/.cline/data/settings/cline_mcp_settings.json"
HOME=$CH python3 "$C/.agents/tools/mcp.py" >/dev/null && HOME=$CH python3 "$C/.agents/tools/mcp.py" --check
# a comment in a file mcp.py rewrites is named, no traceback
printf '{ // mine\n  "mcpServers": {} }\n' > "$CH/.cline/data/settings/cline_mcp_settings.json.c"
cp "$C/.claude/settings.json" "$CH/settings.keep"; printf '{ // mine\n}\n' > "$C/.claude/settings.json"
{ HOME=$CH python3 "$C/.agents/tools/mcp.py" --check 2>&1 || true; } | has '^mcp.py: .claude/settings.json: not JSON'
cp "$CH/settings.keep" "$C/.claude/settings.json"; rm "$CH/settings.keep" "$CH/.cline/data/settings/cline_mcp_settings.json.c"
# the answers file under another name (copier copy -a) is found by its _src_path
(cd "$C" && git mv .copier-answers.yml .copier-answers.caw.yml 2>/dev/null || mv .copier-answers.yml .copier-answers.caw.yml
 test "$(python3 -B -c "import sys; sys.path.insert(0, '.agents/tools'); import mcp; print('cline' in mcp.agents())")" = True
 mv .copier-answers.caw.yml .copier-answers.yml; git add -A . >/dev/null 2>&1 || true)
# a linked worktree (the update skill's temporary one) leaves the per-user file on the main worktree
git -C "$C" add -A && git -C "$C" -c user.email=t@example.invalid -c user.name=t commit -qm c --no-verify
WT=$(mktemp -d); git -C "$C" worktree add -q --detach "$WT/wt" HEAD
(cd "$WT/wt" && HOME=$CH python3 .agents/tools/mcp.py | has 'linked worktree')
grep -q "\"$C/.wiki\"" "$CH/.cline/data/settings/cline_mcp_settings.json"
if grep -q "$WT" "$CH/.cline/data/settings/cline_mcp_settings.json"; then exit 1; fi
git -C "$C" worktree remove --force "$WT/wt"; rm -rf "$WT"
# cline.py: no shared file and nothing to seed; seeded from the container's file; placeholders; hooks back on
out=$(HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py")
[[ $out == *"no API provider in $CH/shared/providers.json yet"* ]]
echo '{"version": 1, "providers": {"litellm": {"settings": {"provider": "litellm", "baseUrl": "https://l.example", "apiKey": "SECRET-KEY", "model": "m1"}}}}' \
    > "$CH/.cline/data/settings/providers.json"
echo '{"hooksEnabled": false, "other": 1}' > "$CH/.cline/data/globalState.json"
out=$(HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py")
[[ $out == *"seeded $CH/shared/providers.json"* && $out == *"lastUsedProvider set to litellm"* && $out == *"litellm https://l.example model m1"* ]]
# a hand edit with a syntax error is named and left alone, not taken for a missing file and replaced
cp -p "$CH/shared/providers.json" "$CH/shared/keep"; printf '{"providers": {"mine": {"settings": {"baseUrl": "https://host-edit",}}}}\n' > "$CH/shared/providers.json"
bad=$(HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py")
[[ $bad == *"WARNING: $CH/shared/providers.json is not valid JSON"* ]]
grep -q host-edit "$CH/shared/providers.json"
mv "$CH/shared/keep" "$CH/shared/providers.json"
[[ $out != *SECRET-KEY* && $out == *"'Enable Hooks' was off"* ]]
test "$(stat -c %a "$CH/shared/providers.json")" = 600
python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); assert d == {"other": 1}, d' "$CH/.cline/data/globalState.json"
# a fresh container: the shared provider into its own providers.json and globalState; a chosen model stays
rm "$CH/.cline/data/settings/providers.json" "$CH/.cline/data/globalState.json"
out=$(HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py")
[[ $out == *"providers.json seeded from the shared file"* && $out == *"provider litellm, model m1"* && $out != *SECRET-KEY* ]]
cmp -s "$CH/shared/providers.json" "$CH/.cline/data/settings/providers.json"
test "$(stat -c %a "$CH/.cline/data/settings/providers.json")" = 600
python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); assert d == {"welcomeViewCompleted": True, "planModeApiProvider": "litellm", "actModeApiProvider": "litellm", "planModeLiteLlmModelId": "m1", "actModeLiteLlmModelId": "m1"}, d' "$CH/.cline/data/globalState.json"
rm "$CH/.cline/data/settings/providers.json"; echo '{"actModeLiteLlmModelId": "mine"}' > "$CH/.cline/data/globalState.json"
HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py" >/dev/null
grep -q '"mine"' "$CH/.cline/data/globalState.json"; if grep -q m1 "$CH/.cline/data/globalState.json"; then exit 1; fi
sed -i 's#https://l.example#https://llm.example.invalid#' "$CH/shared/providers.json"
HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$CH/shared/providers.json python3 "$C/.agents/tools/cline.py" | has 'still holds placeholders'
# init-host: a placeholder providers.json in ~/.cline/devcontainer/shared, user-only, never overwritten; cline.py names it
IH=$(mktemp -d); (cd "$C" && HOME=$IH sh .agents/tools/init-host.sh) | has 'created .*/.cline/devcontainer/shared/providers.json'
test "$(stat -c %a "$IH/.cline/devcontainer/shared/providers.json")" = 600 && test -d "$IH/.cline/devcontainer/chat"
python3 -c 'import json, sys; s = json.load(open(sys.argv[1]))["providers"]["litellm"]["settings"]; assert s["apiKey"] == "PUT-API-KEY-HERE" and s["baseUrl"].startswith("https://"), s' "$IH/.cline/devcontainer/shared/providers.json"
echo '{"kept": 1}' > "$IH/.cline/devcontainer/shared/providers.json"; (cd "$C" && HOME=$IH sh .agents/tools/init-host.sh >/dev/null)
grep -q kept "$IH/.cline/devcontainer/shared/providers.json"
rm "$IH/.cline/devcontainer/shared/providers.json"; (cd "$C" && HOME=$IH sh .agents/tools/init-host.sh >/dev/null)
HOME=$CH CLINE_PROVIDER_SETTINGS_PATH=$IH/.cline/devcontainer/shared/providers.json python3 "$C/.agents/tools/cline.py" | has 'still holds placeholders'
rm -rf "$IH"; IH=$(mktemp -d); (cd "$W" && HOME=$IH sh .agents/tools/init-host.sh >/dev/null)
test ! -e "$IH/.cline" && rm -rf "$IH"   # without cline: no shared folder, no file
rm -rf "$C" "$CH"
# v0.18.0: opencode and kilo: the shared opencode.json (instructions, servers without an environment
# reference; v0.18.4: the same in Kilo's .kilo/kilo.json, its own keys kept), .opencode/opencode.json and Kilo's per-user file for the others, the guard plugins
# (blocking through guard.py, and when it is missing), mounts and the Kilo extension
C=$(mktemp -d); (cd "$C" && git init -q -b main && copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo \
    --data 'agents=[claude-code, opencode, kilo]' --data devcontainer=true "$SRC" . >/dev/null 2>&1)
grep -q '/.opencode-devcontainer/data,target=/home/user/.local/share/opencode,type=bind' "$C/.devcontainer/devcontainer.json"
grep -q '/.kilo-devcontainer/config,target=/home/user/.config/kilo,type=bind' "$C/.devcontainer/devcontainer.json"
grep -q '"kilocode.kilo-code"' "$C/.devcontainer/devcontainer.json"
grep -q '^AGENTS="claude-code opencode kilo"' "$C/.agents/tools/setup.sh" && grep -q '^ensure_agent_opencode()' "$C/.agents/tools/setup.sh"
python3 - "$C/.agents/mcp.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["mcpServers"]["api"] = {"type": "http", "url": "https://x.example/mcp", "headers": {"Authorization": "Bearer ${env:API_TOKEN}"}}
d["mcpServers"]["oc"] = {"command": "oc-tool", "agents": ["opencode"]}
json.dump(d, open(sys.argv[1], "w"), indent=2)
PY
echo '{"model": "mine/m", "instructions": ["CONTRIBUTING.md"]}' > "$C/opencode.json"
mkdir -p "$C/.kilo"; echo '{"disabled_providers": ["kilo"]}' > "$C/.kilo/kilo.json"
KH=$(mktemp -d); mkdir -p "$KH/kilo"; echo '{"mcp": {"own": {"type": "local", "command": ["x"]}}}' > "$KH/kilo/kilo.json"
XDG_CONFIG_HOME=$KH python3 "$C/.agents/tools/mcp.py" >/dev/null && python3 "$C/.agents/tools/mcp.py" --check
python3 - "$C" "$KH/kilo/kilo.json" <<'PY'
import json, sys
c = sys.argv[1]
shared = json.load(open(f"{c}/opencode.json"))
assert shared["model"] == "mine/m" and shared["instructions"] == ["CONTRIBUTING.md", "AGENTS.workflow.md"], shared
assert shared["mcp"] == {"llmwiki": {"type": "local", "command": ["llmwiki-mcp", ".wiki"]}}, shared
assert "{env:" not in open(f"{c}/opencode.json").read()
kp = json.load(open(f"{c}/.kilo/kilo.json"))
assert kp == {"disabled_providers": ["kilo"], "$schema": "https://app.kilo.ai/config.json",
              "instructions": ["AGENTS.workflow.md"], "mcp": shared["mcp"]}, kp
only = json.load(open(f"{c}/.opencode/opencode.json"))["mcp"]
assert only["api"] == {"type": "remote", "url": "https://x.example/mcp", "headers": {"Authorization": "Bearer {env:API_TOKEN}"}}, only
assert only["oc"] == {"type": "local", "command": ["oc-tool"]} and "instructions" not in only, only
kilo = json.load(open(sys.argv[2]))["mcp"]
assert set(kilo) == {"own", "api"} and kilo["api"]["headers"]["Authorization"] == "Bearer {env:API_TOKEN}", kilo
PY
test -f "$KH/kilo/kilo.json.bak"
if python3 "$C/.agents/tools/guard.py" --check 2>/dev/null; then exit 1; fi
python3 "$C/.agents/tools/guard.py" --write >/dev/null && python3 "$C/.agents/tools/guard.py" --check
# the plugins: one top-level re-export of guardPlugin.mjs each (a formatter leaves them as written)
grep -qx 'export { opencodeGuard as default } from "../../.agents/tools/guardPlugin.mjs";' "$C/.opencode/plugins/agent-guard.ts"
grep -qx 'export { AgentGuard } from "../../.agents/tools/guardPlugin.mjs";' "$C/.kilo/plugins/agent-guard.ts"
test "$(grep -vc '^//' "$C/.opencode/plugins/agent-guard.ts")" = 1 && test "$(grep -vc '^//' "$C/.kilo/plugins/agent-guard.ts")" = 1
mkdir -p "$C/.agents/guards"; printf 'def check(call):\n    return "no" if "secret" in call.paths() or "forbidden" in call.commands() else None\n' > "$C/.agents/guards/t.py"
(cd "$C" && echo '{"opencode": {"action": "read", "resources": ["secret"]}}' | python3 .agents/tools/guard.py 2>/dev/null) && exit 1
(cd "$C" && echo '{"opencode": {"action": "shell", "resources": ["forbidden"]}}' | python3 .agents/tools/guard.py 2>/dev/null) && exit 1
(cd "$C" && echo '{"kilo": {"tool": "read", "args": {"filePath": "secret"}}}' | python3 .agents/tools/guard.py 2>/dev/null) && exit 1
(cd "$C" && echo '{"opencode": {"action": "read", "resources": ["open"]}}' | python3 .agents/tools/guard.py)
# guardPlugin.mjs's hooks themselves: OpenCode's evaluate denies, Kilo's tool.execute.before throws, through
# guard.py and when guard.py is missing; with Node 23+ (it strips types) also through the plugin files
cat > "$KH/h.mjs" <<'JS'
const m = await import(process.argv[2])
let evaluate
await m.opencodeGuard.setup({ permission: { hook: async (name, fn) => { evaluate = fn } } })
const oc = (action, resources, metadata) => { const ev = { action, resources, metadata, effect: "allow" }; evaluate(ev); return ev.effect === "deny" ? "denied: " + ev.message : ev.effect }
// Kilo's running MCP servers: "my.srv" (its tools: my_srv_<tool>)
const hooks = await m.AgentGuard({ client: { mcp: { status: async () => ({ data: { "my.srv": { status: "connected" } } }) } } })
const kilo = (tool, args) => hooks["tool.execute.before"]({ tool, sessionID: "s", callID: "c" }, { args }).then(() => "allowed", (e) => "blocked: " + e.message)
console.log([oc("shell", ["forbidden"]), oc("read", ["open"]), await kilo("read", { filePath: "secret" }), await kilo("bash", { command: "ls" }),
  // an MCP call's every string is a path (call.paths()): OpenCode's arguments in metadata.input, Kilo's by server name
  oc("my_srv_open", ["*"], { input: { name: "secret" } }), await kilo("my_srv_open", { name: "secret" }), await kilo("other_open", { name: "secret" })].join(" | "))
JS
out=$(node "$KH/h.mjs" "$C/.agents/tools/guardPlugin.mjs")
[[ $out == "denied: blocked by t.py: no | allow | blocked: blocked by t.py: no | allowed | denied: blocked by t.py: no | blocked: blocked by t.py: no | allowed" ]] || { echo "guardPlugin.mjs: $out"; exit 1; }
if node -e 'process.exit(+process.versions.node.split(".")[0] < 23)' 2>/dev/null; then
    cat > "$KH/p.mjs" <<'JS'
const oc = (await import(process.argv[2])).default, kilo = (await import(process.argv[3])).AgentGuard
console.log(oc.id, typeof oc.setup, typeof kilo)
JS
    [[ $(node "$KH/p.mjs" "$C/.opencode/plugins/agent-guard.ts" "$C/.kilo/plugins/agent-guard.ts") == "copier-agent-workflow-guard function function" ]]
fi
mv "$C/.agents/tools/guard.py" "$KH/guard.py"
[[ $(node "$KH/h.mjs" "$C/.agents/tools/guardPlugin.mjs") == "denied: agent guard missing: "* ]]
mv "$KH/guard.py" "$C/.agents/tools/guard.py"
rm -rf "$C" "$KH"
# Claude entries as symlinks: stubs.py writes them, check.py accepts them (worktree and index).
sed -i 's/^claude_skill_links: .*/claude_skill_links: "symlink"/' backlog/config.yml
python3 backlog/tools/stubs.py >/dev/null
test -L .claude/skills/copier-agent-workflow-close-session
test "$(readlink .claude/skills/copier-agent-workflow-close-session)" = ../../.agents/skills/copier-agent-workflow-close-session
python3 backlog/tools/check.py
git add -A && python3 backlog/tools/check.py --staged
git reset -q
# v0.5.1 regressions (review 2026-12-01)
# a non-ASCII task survives the staged render; a gitlink and a stray file do not break --staged
backlog task create "Über Größe" -m Next -l infra,agent -d "Umlaut title." --priority medium --plain >/dev/null
python3 backlog/tools/derive.py >/dev/null
mkdir -p .claude/skills && echo "notes" > .claude/skills/README.md
git add -A && git update-index --add --cacheinfo "160000,$(git rev-parse HEAD),doc/vendored"
python3 backlog/tools/summary.py --staged && git show :backlog/SUMMARY.md | has 'Über Größe'
python3 backlog/tools/check.py --staged
git rm -q --cached doc/vendored && git reset -q && rm .claude/skills/README.md
# a skill only Claude Code sees: check.py says move, stubs.py does not overwrite a real one
mkdir -p .claude/skills/claude-only && printf -- '---\nname: claude-only\ndescription: x\n---\n\nReal body.\n' > .claude/skills/claude-only/SKILL.md
{ python3 backlog/tools/check.py 2>&1 || true; } > "$W/out.txt"; grep -q 'claude-only/SKILL.md: a skill only Claude Code sees: move it' "$W/out.txt"
rm -r .claude/skills/claude-only
# mcp.py keeps the project's own allow entries, adds nothing twice; Codex root keys stay root keys
python3 - <<'EOF'
import json; p = ".claude/settings.json"; d = json.load(open(p))
d["permissions"]["allow"] += ["Bash(ls:*)", "mcp__llmwiki__wiki_write_page"]; open(p, "w").write(json.dumps(d))
EOF
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/mcp.py >/dev/null
# v0.5.4: a rewrite keeps the file's indent
python3 -c 'import json; p = ".claude/settings.json"; d = json.load(open(p)); open(p, "w").write(json.dumps(d, indent=4) + "\n")'
python3 .agents/tools/mcp.py --check && grep -q '^    "permissions"' .claude/settings.json
python3 - <<'EOF'
import json; a = json.load(open(".claude/settings.json"))["permissions"]["allow"]
assert "Bash(ls:*)" in a and "mcp__llmwiki__wiki_write_page" in a and a.count("mcp__llmwiki__wiki_read_page") == 1, a
EOF
printf '\n[profiles.x]\nmodel = "m"\n' >> .codex/config.toml && python3 .agents/tools/mcp.py >/dev/null
echo 'approval_policy = "never"' >> .codex/config.toml
python3 - <<'EOF'
import tomllib; d = tomllib.load(open(".codex/config.toml", "rb"))
assert d["mcp_servers"]["llmwiki"]["command"] == "llmwiki-mcp" and d["profiles"]["x"]["model"] == "m", d
EOF
python3 .agents/tools/mcp.py --check
# ${env:NAME} per agent: Claude ${NAME}, Cursor as written, Codex by variable name; else an error
cp .agents/mcp.json "$W/mcp.json.bak"
cat > .agents/mcp.json <<'EOF'
{"mcpServers": {
 "web": {"type": "http", "url": "https://x/mcp", "headers": {"Authorization": "Bearer ${env:TOK}", "X-Key": "${env:KEY}", "X-Static": "v"}},
 "tool": {"type": "stdio", "command": "s", "env": {"API_KEY": "${env:API_KEY}", "MODE": "x"}}}}
EOF
python3 .agents/tools/mcp.py >/dev/null
python3 - <<'EOF'
import json, tomllib
c = json.load(open(".mcp.json"))["mcpServers"]; u = json.load(open(".cursor/mcp.json"))["mcpServers"]
x = tomllib.load(open(".codex/config.toml", "rb"))["mcp_servers"]
assert c["web"]["headers"]["Authorization"] == "Bearer ${TOK}" and c["tool"]["env"]["API_KEY"] == "${API_KEY}", c
assert u["web"]["headers"]["X-Key"] == "${env:KEY}", u
assert x["web"]["bearer_token_env_var"] == "TOK" and x["web"]["env_http_headers"] == {"X-Key": "KEY"}, x
assert x["web"]["http_headers"] == {"X-Static": "v"} and x["tool"]["env_vars"] == ["API_KEY"] and x["tool"]["env"] == {"MODE": "x"}, x
EOF
sed -i 's/"X-Static": "v"/"X-Static": "pre-${env:KEY}"/' .agents/mcp.json
{ python3 .agents/tools/mcp.py 2>&1 || true; } | has "Codex cannot read an environment variable there"
sed -i 's/pre-\${env:KEY}/v/; s/"MODE": "x"/"MODE": "${MODE}"/' .agents/mcp.json
{ python3 .agents/tools/mcp.py 2>&1 || true; } | has 'write environment values as'
cp "$W/mcp.json.bak" .agents/mcp.json && python3 .agents/tools/mcp.py >/dev/null
# v0.16.6: mcp.py sets attribution empty when missing (no Co-Authored-By) and keeps a project's own
python3 - <<'EOF'
import json; p = ".claude/settings.json"; d = json.load(open(p))
assert d["attribution"] == {"commit": "", "pr": ""}, d.get("attribution")
d["attribution"] = {"commit": "x"}; open(p, "w").write(json.dumps(d))
EOF
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/mcp.py --check
python3 -c 'import json; a = json.load(open(".claude/settings.json"))["attribution"]; assert a == {"commit": "x"}, a'
# mcp.py adds an ask rule for setup.sh (auto mode's classifier denies it) and keeps the project's own ask
# rules; settings.json re-saved in another layout without a final newline passes --check
python3 - <<'EOF'
import json; p = ".claude/settings.json"; d = json.load(open(p))
assert "Bash(bash .agents/tools/setup.sh:*)" in d["permissions"]["ask"], d["permissions"]
d["permissions"]["ask"] = ["Bash(make deploy:*)"]; open(p, "w").write(json.dumps(d, indent=4))
EOF
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/mcp.py --check
python3 -c 'import json; a = json.load(open(".claude/settings.json"))["permissions"]["ask"]; assert a[0] == "Bash(make deploy:*)" and len(a) == 3, a'
python3 -c 'import json; p = ".claude/settings.json"; d = json.load(open(p)); open(p, "w").write(json.dumps(d, indent=2))'
python3 .agents/tools/mcp.py --check
# v0.16.6: sessionCost.py reads a transcript's first-call usage and its recorded request
SC=$(mktemp -d); mkdir -p "$SC/.claude/projects/-p-x"
python3 - "$SC/.claude/projects/-p-x/s1.jsonl" <<'EOF'
import json, sys
rows = [{"type": "user", "timestamp": "2026-01-01T00:00:00Z", "message": {"content": "<command-name>/clear</command-name>"}},
        {"type": "api-request-shape", "shape": {"system": [{"type": "text", "text": "S" * 300}], "tools": [{"name": "Bash"}, {"name": "mcp__w__q"}]}},
        {"type": "api-request-blob", "hash": "h1", "message": {"role": "user", "content": [{"type": "text", "text": "A" * 300}]}},
        {"type": "api-request", "tail": ["h1"]},
        {"type": "assistant", "message": {"model": "m", "usage": {"input_tokens": 1, "cache_read_input_tokens": 100, "cache_creation_input_tokens": 120}}}]
open(sys.argv[1], "w").write("\n".join(json.dumps(r) for r in rows) + "\n")
EOF
CLAUDE_CONFIG_DIR="$SC/.claude" python3 .agents/tools/sessionCost.py --project /p/x history | grep -Eq 'clear +221 +100 +120 +m$'
CLAUDE_CONFIG_DIR="$SC/.claude" python3 .agents/tools/sessionCost.py breakdown "$SC/.claude/projects/-p-x/s1.jsonl" | has 'mcp w'
# v0.16.10: overrides names a skillOverrides key that no listed skill has, and passes when all do
python3 - <<'EOF'
import json; p = ".claude/settings.json"; d = json.load(open(p))
d["skillOverrides"] = {"p:docx": "off", "p:gone": "off"}; open(p, "w").write(json.dumps(d))
EOF
echo '{"type":"system","subtype":"init","skills":["p:docx"],"slash_commands":[]}' > "$SC/init.jsonl"
if CLAUDE_CONFIG_DIR="$SC/.claude" python3 .agents/tools/sessionCost.py overrides --listing "$SC/init.jsonl" > "$SC/out"; then exit 1; fi
grep -q 'names no skill: p:gone' "$SC/out"
if grep -q 'p:docx' "$SC/out"; then exit 1; fi
echo '{"type":"system","subtype":"init","skills":["p:docx","p:gone"],"slash_commands":[]}' > "$SC/init.jsonl"
CLAUDE_CONFIG_DIR="$SC/.claude" python3 .agents/tools/sessionCost.py overrides --listing "$SC/init.jsonl" | has '2 of 2'
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/mcp.py --check
rm -rf "$SC"
# v0.16.8: keep-alive hook registered once; its instruction, its opt-out; the user rule merged once,
# the built-in rules and a user's own rules kept
python3 - <<'EOF2'
import json
s = json.load(open(".claude/settings.json"))["hooks"]["SessionStart"]
assert sum(".agents/tools/keepAlive.py" in h["command"] for e in s for h in e["hooks"]) == 1, s
assert s[0]["matcher"] == "startup|resume", s
EOF2
echo '{}' | python3 .agents/tools/keepAlive.py | has 'CronCreate with cron'
# v0.18.3: the ping answers "<date time>: ah ah ah ah, stayin’ alive" from `date`
echo '{}' | CLAUDE_KEEPALIVE=ping python3 .agents/tools/keepAlive.py | python3 -c 'import json, sys; assert "\"<its output>: ah ah ah ah, stayin’ alive\"" in json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"]'
KA=$(mktemp -d)
echo '{}' | CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py | has 'lacks the keep-alive auto mode rule'
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install >/dev/null
if echo '{}' | CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py | has 'lacks the'; then exit 1; fi
echo '{}' | CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py | has 'If CronCreate is denied, tell the person'
printf '{\n\t"autoMode": null,\n\t"model": "m"\n}\n' > "$KA/settings.json"
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install >/dev/null && grep -q "$(printf '^\t"model": "m"')" "$KA/settings.json"
# an older release's rule (another job) counts as missing; --install replaces it
printf '{"autoMode": {"allow": ["$defaults", "Prompt-Cache Keep-Alive: an older text"]}}\n' > "$KA/settings.json"
echo '{}' | CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py | has 'lacks the keep-alive auto mode rule'
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install | has written
if echo '{}' | CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py | has 'lacks the'; then exit 1; fi
test "$(grep -c 'Prompt-Cache Keep-Alive:' "$KA/settings.json")" = 1
rm -rf "$KA"
test -z "$(echo '{}' | CLAUDE_KEEPALIVE=0 python3 .agents/tools/keepAlive.py)"
# a ping after work saves the session by the skill (which exists, with its Claude entry) and says
# so in its line; CLAUDE_KEEPALIVE=ping only pings; the auto mode rule names the save
echo '{}' | python3 .agents/tools/keepAlive.py | python3 -c 'import json, sys; c = json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"]; assert "follow the skill copier-agent-workflow-save-session, quiet, then answer exactly \"<its output>: ah ah ah ah, stayin’ alive; saved <the tasks noted, as T-### (brief)>; wiki: <the pages written>\"" in c and "\"<its output>: ah ah ah ah, stayin’ alive; nothing to save\"" in c, c'
grep -q '^name: copier-agent-workflow-save-session$' .agents/skills/copier-agent-workflow-save-session/SKILL.md
test -e .claude/skills/copier-agent-workflow-save-session/SKILL.md
# the keep-alive switched from the chat: both skills exist with their Claude entries; the hook names the off skill
for x in on off; do grep -q "^name: copier-agent-workflow-keep-alive-$x\$" .agents/skills/copier-agent-workflow-keep-alive-$x/SKILL.md; test -e .claude/skills/copier-agent-workflow-keep-alive-$x/SKILL.md; done
echo '{}' | python3 .agents/tools/keepAlive.py | has 'skill copier-agent-workflow-keep-alive-off'
# closing a session turns it off, after the commit and before the report
python3 - <<'PY'
t = open('.agents/skills/copier-agent-workflow-close-session/SKILL.md', encoding='utf-8').read()
assert t.index('**Commit**') < t.index('skill copier-agent-workflow-keep-alive-off') < t.index('**Report**')
PY
echo '{}' | CLAUDE_KEEPALIVE=ping python3 .agents/tools/keepAlive.py | has 'CronCreate with cron'
if echo '{}' | CLAUDE_KEEPALIVE=ping python3 .agents/tools/keepAlive.py | has 'save-session'; then exit 1; fi
python3 -c "import sys; sys.path.insert(0, '.agents/tools'); import keepAlive as k; assert k.SKILL in k.RULE and k.SAVED in k.RULE and k.NOTHING in k.RULE and k.job_prompt(False).endswith(k.PING + chr(34) + '; no other tools, nothing else')"
KA=$(mktemp -d)
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install | has written
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install | has 'rule in'
printf '{\n    "autoMode": {"allow": ["$defaults", "Mine: x"]},\n    "model": "m"\n}\n' > "$KA/settings.json"
CLAUDE_CONFIG_DIR="$KA" python3 .agents/tools/keepAlive.py --install >/dev/null
python3 - "$KA/settings.json" <<'EOF2'
import json, sys
d = json.load(open(sys.argv[1])); a = d["autoMode"]["allow"]
assert a[:2] == ["$defaults", "Mine: x"] and len(a) == 3 and a[2].startswith("Prompt-Cache Keep-Alive:") and d["model"] == "m", d
EOF2
rm -rf "$KA"
# symlink mode survives a copier update from v0.5.0 (the update wrote stubs through the links)
Y=$(mktemp -d)
cd "$Y"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref v0.5.0 --data project_name=demo --data claude_skill_links=symlink "$SRC" . >/dev/null
python3 .agents/tools/mcp.py >/dev/null && python3 backlog/tools/stubs.py >/dev/null
git add -A && git commit -qm v050 --no-verify
copier update --trust --defaults --vcs-ref HEAD >/dev/null
test "$(python3 -c "import sys; sys.path.insert(0, 'backlog/tools'); import backlog_files as bf; print('stub' if bf.is_stub(open('.agents/skills/copier-agent-workflow-close-session/SKILL.md').read()) else 'real')")" = real
test -L .claude/skills/copier-agent-workflow-close-session
# v0.17.3: the Built -> Verify rename (v0.16.12) is a migration with the version v0.17.3: an update
# from before it moves the task files (archived ones too) and the reordered statuses, also in a
# project past v0.16.12 that missed the manual step; once; an update from v0.17.3 on does not run
# it. The template is a tagged clone of this worktree (v99.0.0, v99.0.1): before the real tag,
# copier reads HEAD as 0.17.2.postN, below the migration's version.
M=$(mktemp -d); T=$(mktemp -d)
git clone -q "$SRC" "$T"; git -C "$T" rm -rqf . >/dev/null
(cd "$SRC" && git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t "$T")
git -C "$T" add -A; git -C "$T" -c user.email=t@example.invalid -c user.name=t commit -qm worktree --allow-empty --no-verify
git -C "$T" -c user.email=t@example.invalid -c user.name=t tag -a v99.0.0 -m v99.0.0
git -C "$T" -c user.email=t@example.invalid -c user.name=t commit -qm next --allow-empty --no-verify
git -C "$T" -c user.email=t@example.invalid -c user.name=t tag -a v99.0.1 -m v99.0.1
built_task() {
    mkdir -p "$(dirname "$1")"
    printf -- "---\nid: %s\ntitle: Built task\nstatus: Built\nassignee: []\ncreated_date: '2026-12-01'\nlabels: [docs, agent]\nmilestone: m-0\ndependencies: []\nrequires: [\"hands: run it\"]\n---\n\nstatus: Built\n" "$2" > "$1"
}
for run in v0.16.11:v99.0.0 v0.17.2:v99.0.0 v99.0.0:v99.0.1; do
    from=${run%:*}; to=${run#*:}
    rm -rf "$M"; mkdir "$M"; cd "$M"
    git init -q -b main; git config user.email test@example.invalid; git config user.name test
    copier copy --trust --defaults --vcs-ref "$from" --data project_name=demo "$T" . >/dev/null 2>&1
    sed -i 's/^statuses: .*/statuses: ["Ready", "WIP", "Built", "Done", "Decision", "Go", "Hands", "Dependency", "Upstream-release", "Event", "On-demand", "Recurring"]/' backlog/config.yml
    built_task "backlog/tasks/t-001 - Built-task.md" T-001
    built_task "backlog/archive/tasks/t-002 - Built-task.md" T-002
    git add -A; git commit -qm "$from" --no-verify
    copier update --trust --defaults --vcs-ref "$to" >/dev/null 2>&1
    if [ "$from" != v99.0.0 ]; then
        ! grep -rq '^status: Built$' backlog/tasks backlog/archive/tasks
        grep -q '^statuses: \["Ready", "WIP", "Verify", "Done",' backlog/config.yml
        tail -1 'backlog/tasks/t-001 - Built-task.md' | has -x 'status: Built'   # the body stays
        git add -A; python3 .agents/tools/rename_status.py Built Verify | has ': 0 file(s)$'
        git diff --quiet   # the second run changed nothing
    else
        grep -q '^status: Built$' 'backlog/archive/tasks/t-002 - Built-task.md' && grep -q '"Built"' backlog/config.yml
    fi
done
# v0.19.0: mainline (skill copier-agent-workflow-mainline) - copier recopy --force puts a local edit of a template
# file back to the template (git diff shows it for review), keeps a _skip_if_exists file and takes
# a changed answer.
git add -A; git commit -qm updated --no-verify
echo "local edit" >> AGENTS.workflow.md; echo "# local" >> backlog/config.yml
git commit -qam local --no-verify
copier recopy --trust --force --vcs-ref v99.0.1 --data 'agents=["claude-code","kilo"]' >/dev/null 2>&1
if grep -q '^local edit$' AGENTS.workflow.md; then exit 1; fi
git diff HEAD -- AGENTS.workflow.md | has '^-local edit$'
tail -1 backlog/config.yml | has -x '# local'
grep -qx -- '- kilo' .copier-answers.yml
test -f .agents/skills/copier-agent-workflow-upload/SKILL.md && test -f .claude/skills/copier-agent-workflow-upload/SKILL.md
test -f .agents/skills/copier-agent-workflow-mainline/SKILL.md && test -f .claude/skills/copier-agent-workflow-mainline/SKILL.md
if grep -q 'recopy' .agents/skills/copier-agent-workflow-update/SKILL.md; then exit 1; fi
# copier.yml validators: a string for a list answer and an empty name are refused; a name with
# quotes renders valid YAML and JSONC (it broke backlog/config.yml and base.jsonc, copier exiting 0)
VA=$(mktemp -d); (cd "$VA" && git init -q -b main
 if copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo --data 'skill_dirs=shared/.agents/skills' "$SRC" . >/dev/null 2>"$VA/.err"; then exit 1; fi
 grep -q "skill_dirs: a YAML list of strings" "$VA/.err"
 if copier copy --trust --defaults --vcs-ref HEAD --data 'project_name= ' "$SRC" . >/dev/null 2>&1; then exit 1; fi
 copier copy --trust --defaults --vcs-ref HEAD --data 'project_name=my "proj" $x' --data devcontainer=true "$SRC" . >/dev/null 2>&1
 test "$(python3 -c "import sys; sys.path.insert(0, 'backlog/tools'); import backlog_files as bf; print(bf.config()['project_name'])")" = 'my "proj" $x'
 python3 .agents/tools/devcontainer.py --check
 grep -q '"name": "my \\"proj\\" $x"' .devcontainer/devcontainer.json)
rm -rf "$VA"
# Coverage on a fresh copy (no state from above): check.py findings, summary.py, next.py, stubs.py,
# rename_status.py, derive.py
NC=$(mktemp -d); cd "$NC"; DST=$NC
git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo "$SRC" . >/dev/null 2>&1
python3 .agents/tools/mcp.py >/dev/null; python3 .agents/tools/guard.py --write >/dev/null
python3 backlog/tools/stubs.py >/dev/null; python3 backlog/tools/summary.py
git add -A; git commit -qm init; python3 backlog/tools/check.py
# check.py findings, each from one bad task or config line, all in one run
tf() {   # tf <file> <id> <title> <status> <labels> <milestone> [extra front matter lines]
    mkdir -p "$(dirname "$1")"
    printf -- "---\nid: %s\ntitle: %s\nstatus: %s\nassignee: []\ncreated_date: '2026-12-01'\nlabels: [%s]\nmilestone: %s\ndependencies: []\n%b---\n\n## Description\n\n<!-- SECTION:DESCRIPTION:BEGIN -->\nDo it.\n<!-- SECTION:DESCRIPTION:END -->\n" \
        "$2" "$3" "$4" "$5" "$6" "${7:-}" > "$1"
}
TB=backlog/tasks; TA=backlog/archive/tasks
tf "$TB/t-010 - Dup-one.md" T-010 "Dup one" Ready "repo, agent" m-0
tf "$TB/t-010 - Dup-two.md" T-010 "Dup two" Ready "repo, agent" m-0
tf "$TA/t-011 - Old-one.md" T-011 "Old one" Done "repo, agent" m-0
tf "$TB/t-011 - Reused.md" T-011 "Reused" Ready "repo, agent" m-0
tf "$TA/t-026 - Old-two.md" T-026 "Old two" Done "repo, agent" m-0
tf "$TB/t-012 - Wrong-file.md" T-013 "Wrong file" Ready "repo, agent" m-0
tf "$TB/t-014 - Long.md" T-014 "Far too long a title here" Ready "repo, agent" m-0
tf "$TB/t-015 - Bad-status.md" T-015 "Bad status" Bogus "repo, agent" m-0
tf "$TB/t-016 - Bad-milestone.md" T-016 "Bad milestone" Ready "repo, agent" m-9
tf "$TB/t-017 - Bad-label.md" T-017 "Bad label" Ready "repo, agent, zzz" m-0
tf "$TB/t-018 - Two-topics.md" T-018 "Two topics" Ready "repo, docs, agent" m-0
tf "$TB/t-019 - Actor-first.md" T-019 "Actor first" Ready "agent, repo" m-0
tf "$TB/t-020 - No-actor.md" T-020 "No actor" Ready "repo" m-0
tf "$TB/t-021 - Actor-late.md" T-021 "Actor late" Ready "repo, security, agent" m-0
tf "$TB/t-022 - Dep-archived.md" T-022 "Dep archived" Ready "repo, agent" m-0
tf "$TB/t-023 - Dep-unknown.md" T-023 "Dep unknown" Ready "repo, agent" m-0
sed -i 's/^dependencies: \[\]$/dependencies: [T-026]/' "$TB/t-022 - Dep-archived.md"
sed -i 's/^dependencies: \[\]$/dependencies: [T-999]/' "$TB/t-023 - Dep-unknown.md"
tf "$TB/t-024 - Orphan-part.md" T-024 "Orphan part" Ready "repo, agent" m-0 "parent_task_id: T-026\n"
tf "$TB/t-025 - No-trigger.md" T-025 "No trigger" Recurring "repo, agent, recurring" m-5
cp backlog/milestones/m-0*.md "backlog/milestones/m-0 - next-copy.md"
printf '<<<<<<< ours\nx\n>>>>>>> theirs\n' >> "$TB/t-010 - Dup-one.md"
mkdir -p doc; echo 'Old form: T014.' > doc/old.md
cp backlog/config.yml "$DST/.cfg"
sed -i 's/"Hands", //; s/, "recurring"\]/]/; s/^topic_labels: \[/topic_labels: ["extra", /' backlog/config.yml
python3 backlog/tools/check.py > "$DST/.chk" 2>&1 || true
for want in \
    "t-010 - Dup-two.md: id 'T-010' is also" \
    "t-011 - Reused.md: id 'T-011' belongs to an archived task" \
    "t-012 - Wrong-file.md: id 'T-013' does not match the filename" \
    "t-014 - Long.md: title 'Far too long a title here' must be a brief of 1-4 words" \
    "t-015 - Bad-status.md: status 'Bogus' not in config statuses" \
    "t-016 - Bad-milestone.md: milestone 'm-9' unknown" \
    "t-017 - Bad-label.md: label 'zzz' not in config labels" \
    "t-018 - Two-topics.md: needs exactly one topic label" \
    "t-019 - Actor-first.md: the topic label comes first" \
    "t-020 - No-actor.md: needs exactly one actor label" \
    "t-021 - Actor-late.md: the actor label goes right after the topic label" \
    "t-022 - Dep-archived.md: depends on archived T-026" \
    "t-023 - Dep-unknown.md: depends on unknown T-999" \
    "t-024 - Orphan-part.md: parent T-026 is archived but this subtask is open" \
    "t-025 - No-trigger.md: a Recurring task needs a due_date or a requires: trigger" \
    "backlog/milestones: m-0 defined twice" \
    "t-010 - Dup-one.md: conflict marker" \
    "doc/old.md:1: task reference 'T014' needs the form" \
    "backlog/config.yml: topic_labels names 'extra', which \`labels\` lacks" \
    "backlog/config.yml: \`labels\` lacks 'recurring'" \
    "backlog/config.yml: \`statuses\` lacks 'Hands' (set by derive.py)"; do
    grep -qF "$want" "$DST/.chk" || { echo "check.py: missing finding: $want"; cat "$DST/.chk"; exit 1; }
done
cp "$DST/.cfg" backlog/config.yml; rm -f "$DST/.cfg" "$DST/.chk" doc/old.md "backlog/milestones/m-0 - next-copy.md"
rm -f "$TB"/t-0[12]*.md "$TA"/t-011*.md "$TA"/t-026*.md
python3 backlog/tools/check.py
# summary.py: --stdout writes nothing; drafts, a task without a section, an epic's parts, links rebased from tasks/
rm backlog/SUMMARY.md; python3 backlog/tools/summary.py --stdout > "$DST/.sum"; test ! -e backlog/SUMMARY.md
python3 backlog/tools/summary.py; cmp "$DST/.sum" backlog/SUMMARY.md; rm "$DST/.sum"
mkdir -p backlog/drafts; printf -- "---\nid: DRAFT-1\ntitle: An idea\n---\n" > "backlog/drafts/draft-1 - An-idea.md"
tf "$TB/t-030 - Epic.md" T-030 "Epic" Ready "repo, agent" m-0
tf "$TB/t-031 - Part-open.md" T-031 "Part open" Ready "repo, agent" m-0 "parent_task_id: T-030\n"
tf "$TA/t-032 - Part-done.md" T-032 "Part done" Done "repo, agent" m-0 "parent_task_id: T-030\n"
tf "$TB/t-033 - Loose.md" T-033 "Loose" Ready "repo, agent" m-9
sed -i 's|^Do it\.$|See [the doc](../../doc/x.md#part), [a site](https://example.invalid/a) and [above](#top).|' "$TB/t-033 - Loose.md"
python3 backlog/tools/summary.py; S=backlog/SUMMARY.md
grep -q '^Open tasks: [0-9]*\. Drafts (the maintainer.s incoming items): 1\.$' $S
sed -n '/^## Drafts$/,/^## /p' $S | has -x -- '- DRAFT-1 (An idea)'
grep -q '^| \[T-030 (Epic)\](tasks/t-030%20-%20Epic.md) | Ready, parts 1/2 |' $S
grep -q '^| \[T-031 (Part open)\](tasks/.*) | Ready, part of T-030 |' $S
sed -n '/^## Without a section$/,$p' $S | has '^| \[T-033 (Loose)\]'
grep -qF 'See [the doc](../doc/x.md#part), [a site](https://example.invalid/a) and [above](#top).' $S
rm -r backlog/drafts "$TB"/t-03[013]*.md "$TA"/t-032*.md; python3 backlog/tools/summary.py
# next.py: --actor filters, --all adds Ready tasks outside Next, an epic with open parts is not listed (its parts are)
tf "$TB/t-040 - Agent-work.md" T-040 "Agent work" Ready "repo, agent" m-0
tf "$TB/t-041 - Person-work.md" T-041 "Person work" Ready "repo, person" m-0
tf "$TB/t-042 - Later-work.md" T-042 "Later work" Ready "repo, agent" m-4
tf "$TB/t-043 - Big-epic.md" T-043 "Big epic" Ready "repo, agent" m-0
tf "$TB/t-044 - Epic-part.md" T-044 "Epic part" Ready "repo, agent" m-0 "parent_task_id: T-043\n"
python3 backlog/tools/next.py > "$DST/.nx"
grep -q '^  T-040 (Agent work)  \[agent\]' "$DST/.nx" && grep -q '^  T-041 (Person work)  \[person\]' "$DST/.nx"
grep -q '^  T-044 (Epic part)' "$DST/.nx"
if grep -q 'T-043\|T-042\|^Ready elsewhere' "$DST/.nx"; then exit 1; fi
python3 backlog/tools/next.py --actor person > "$DST/.nx"
grep -q 'T-041 (Person work)' "$DST/.nx"; if grep -q 'T-040' "$DST/.nx"; then exit 1; fi
python3 backlog/tools/next.py --all | sed -n '/^Ready elsewhere/,$p' | has '^  T-042 (Later work)  \[agent\]  (Future)$'
rm "$DST/.nx" "$TB"/t-04[0-4]*.md
# stubs.py never overwrites a skill: a real SKILL.md where a stub goes (stub mode) and a folder holding more
# than a stub where a link goes (symlink mode) stop it with the fix
E=.claude/skills/copier-agent-workflow-upload; cp "$E/SKILL.md" "$DST/.stub"
printf -- '---\nname: copier-agent-workflow-upload\ndescription: x\n---\n\nA real skill body.\n' > "$E/SKILL.md"
{ python3 backlog/tools/stubs.py 2>&1 || true; } | has "SKILL.md is a real skill, not a stub: merge it into"
cp "$DST/.stub" "$E/SKILL.md"; touch "$E/notes.md"; cp backlog/config.yml "$DST/.cfg"
if grep -q '^claude_skill_links:' backlog/config.yml; then sed -i 's/^claude_skill_links:.*/claude_skill_links: symlink/' backlog/config.yml
else echo 'claude_skill_links: symlink' >> backlog/config.yml; fi
{ python3 backlog/tools/stubs.py 2>&1 || true; } | has "$E holds more than a stub: move it to .agents/skills/ first"
rm "$E/notes.md"; cp "$DST/.cfg" backlog/config.yml; rm "$DST/.cfg" "$DST/.stub"
python3 backlog/tools/stubs.py >/dev/null; python3 backlog/tools/stubs.py | (! has .); git diff --quiet -- .claude
# rename_status.py: block list and flow list, <old> dropped where <new> is listed, default_status, CRLF kept;
# a SUMMARY.md that does not render is exit 1 with the reason
python3 -B - <<'EOF'
import sys; sys.path.insert(0, ".agents/tools"); import rename_status as R
blk = 'default_status: "Built"\r\nstatuses:\r\n  - Ready\r\n  - "Built"\r\n  - Done\r\nlabels: [a]\r\n'
out = R.rename_statuses(blk, "Built", "Verify")
assert out == 'default_status: "Verify"\r\nstatuses:\r\n  - Ready\r\n  - "Verify"\r\n  - Done\r\nlabels: [a]\r\n', repr(out)
both = "statuses:\n  - Built\n  - Verify\n"
assert R.rename_statuses(both, "Built", "Verify") == "statuses:\n  - Verify\n", R.rename_statuses(both, "Built", "Verify")
flow = 'statuses: ["Ready", "Built", "Verify"]\n'
assert R.rename_statuses(flow, "Built", "Verify") == 'statuses: ["Ready", "Verify"]\n'
assert R.rename_statuses("statuses: [Ready]\n", "Built", "Verify") == "statuses: [Ready]\n"
task = "---\r\nid: T-1\r\nstatus: Built\r\n---\r\n\r\nstatus: Built\r\n"
assert R.rename_task(task, "Built", "Verify") == "---\r\nid: T-1\r\nstatus: Verify\r\n---\r\n\r\nstatus: Built\r\n"
EOF
tf "$TB/t-050 - Old-status.md" T-050 "Old status" Ready "repo, agent" m-0
sed -i 's/^status: Ready$/status: Built/' "$TB/t-050 - Old-status.md"
cp backlog/tools/summary.py "$DST/.sumpy"; printf 'import sys\nsys.exit(3)\n' > backlog/tools/summary.py
rc=0; python3 .agents/tools/rename_status.py Built Ready > /dev/null 2> "$DST/.rn" || rc=$?
test "$rc" = 1 && grep -q 'SUMMARY.md did NOT render (summary.py exit 3' "$DST/.rn"
grep -qx 'status: Ready' "$TB/t-050 - Old-status.md"
cp "$DST/.sumpy" backlog/tools/summary.py; rm "$DST/.sumpy" "$DST/.rn" "$TB/t-050 - Old-status.md"
python3 backlog/tools/summary.py
# derive.py: a label list at column 0 is replaced whole, a task without a labels key gets one, a CRLF file stays CRLF
D0="$TB/t-060 - Column-zero.md"; D1="$TB/t-061 - No-labels.md"; D2="$TB/t-062 - Crlf-task.md"
printf -- "---\nid: T-060\ntitle: Column zero\nstatus: Ready\nlabels:\n- agent\n- repo\nmilestone: m-0\ndependencies: []\n---\n\nBody.\n" > "$D0"
printf -- "---\nid: T-061\ntitle: No labels\nstatus: Ready\nmilestone: m-5\ndue_date: 2099-01-01\ndependencies: []\n---\n\nBody.\n" > "$D1"
printf -- "---\r\nid: T-062\r\ntitle: Crlf task\r\nstatus: Ready\r\nlabels: [agent, repo]\r\nmilestone: m-0\r\ndependencies: [T-999]\r\n---\r\n\r\nBody.\r\n" > "$D2"
python3 backlog/tools/derive.py > /dev/null
test "$(sed -n '/^labels:/,/^milestone:/p' "$D0")" = "$(printf 'labels:\n  - repo\n  - agent\nmilestone: m-0')"
grep -qx 'status: Recurring' "$D1" && test "$(sed -n '/^labels:/,/^---$/p' "$D1")" = "$(printf 'labels:\n  - recurring\n---')"
test "$(grep -c $'\r$' "$D2")" = "$(wc -l < "$D2")" && grep -q $'^status: Dependency\r$' "$D2" && grep -q $'^  - repo\r$' "$D2"
python3 backlog/tools/derive.py | (! has .)
rm "$D0" "$D1" "$D2"
python3 backlog/tools/check.py; cd /; rm -rf "$NC"
# Subversion (answer vcs=svn): no git files are rendered; the gate tools ask svn (backlog/tools/vcs.py);
# precommit.sh is the step before `svn commit` and refuses a working copy that is behind; the guard blocks
# the svn commands that take or destroy others' work; svn_update.py carries a copier update through a
# temporary git repository.
command -v svn >/dev/null && command -v svnadmin >/dev/null || { echo "the svn tests need svn and svnadmin on PATH" >&2; exit 1; }
SV=$(mktemp -d); svnadmin create "$SV/repo"; URL="file://$SV/repo"
svn checkout -q "$URL/" "$SV/wc"; cd "$SV/wc"
copier copy --trust --defaults --vcs-ref HEAD --data project_name=svndemo --data vcs=svn "$SRC" . >/dev/null
for f in .githooks .gitattributes backlog/.gitattributes backlog/tools/.gitignore .agents/tools/prepush.sh \
         .agents/tools/stale_index.py .agents/guards/git_bypass.py; do test ! -e "$f"; done
test -f .agents/guards/svn_safe.py && test -f .agents/tools/svn_update.py && test -f backlog/tools/vcs.py
grep -qx '## Subversion' AGENTS.workflow.md; if grep -qx '## Git' AGENTS.workflow.md; then exit 1; fi
grep -q 'history → the svn log\.' AGENTS.workflow.md
python3 -c 'import json, re, sys; r = json.loads(re.sub(r"(?m)^\s*//.*$", "", open(".vscode/extensions.json").read()))["recommendations"]
sys.exit(r != ["anthropic.claude-code", "ysamlan.vscode-backlog-md", "johnstoncode.svn-scm", "bierner.markdown-mermaid"])'
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null
python3 backlog/tools/stubs.py && python3 backlog/tools/summary.py
test "$(python3 backlog/tools/vcs.py kind)" = svn
svn add -q --force .
if svn status | has __pycache__; then exit 1; fi            # svn's default global-ignores cover it
bash .agents/tools/precommit.sh --all                        # added, not yet committed: versioned already
svn commit -q -m render . && svn update -q
bash .agents/tools/precommit.sh --all && bash .agents/tools/precommit.sh
python3 .agents/tools/guard.py --selftest >/dev/null && python3 .agents/tools/guard.py --check
# --staged has no index to read: the tools take the working copy, summary.py writes the file
python3 backlog/tools/check.py --staged && python3 backlog/tools/summary.py --staged && test -z "$(svn status -q)"
# the guard: a commit without paths, a recursive revert of the root, a cleanup that deletes, a switch
CMD=$(python3 -c "import json; print(json.load(open('.claude/settings.json'))['hooks']['PreToolUse'][0]['hooks'][0]['command'])")
svnhook() { local rc=0; printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | env -u CLAUDE_PROJECT_DIR bash -c "$CMD" 2>"$SV/hook.err" || rc=$?; echo "$rc"; }
test "$(svnhook 'svn commit -m x')" = 2 && grep -q 'svn_safe.py' "$SV/hook.err" && grep -q 'name the item' "$SV/hook.err"
test "$(svnhook 'svn revert -R .')" = 2 && test "$(svnhook 'svn cleanup --remove-ignored')" = 2 && test "$(svnhook 'svn switch ^/b')" = 2
test "$(svnhook 'svn commit AGENTS.md -F /tmp/m')" = 0 && test "$(svnhook 'svn revert -R doc')" = 0 && test "$(svnhook 'svn update')" = 0
# behind the repository: precommit.sh refuses until `svn update`; --all only warns
svn checkout -q "$URL/" "$SV/wc2"
(cd "$SV/wc2" && echo "# from another session" >> AGENTS.md && svn commit -q -m other AGENTS.md)
rc=0; bash .agents/tools/precommit.sh 2>"$SV/err" || rc=$?; test "$rc" = 1 && grep -q 'behind the repository (1 path(s), e.g. AGENTS.md): run `svn update`' "$SV/err"
bash .agents/tools/precommit.sh --all 2>"$SV/err" && grep -q 'behind the repository' "$SV/err"
svn update -q && bash .agents/tools/precommit.sh 2>"$SV/err" && test ! -s "$SV/err"
# the server unreachable: the commit check fails (a commit needs it anyway), the gate warns and runs
mv "$SV/repo" "$SV/repo.off"
rc=0; bash .agents/tools/precommit.sh 2>"$SV/err" || rc=$?; test "$rc" = 1 && grep -q 'cannot ask the svn server' "$SV/err"
bash .agents/tools/precommit.sh --all 2>"$SV/err" && grep -q 'cannot ask the svn server' "$SV/err"
mv "$SV/repo.off" "$SV/repo"
# a REMOVE-WHEN marker counts in a versioned file only; markdown and binary files are left out
mkdir src && echo '# REMOVE-WHEN(T-999)' > src/a.sh && printf 'REMOVE-WHEN(T-998)\0' > src/a.bin && echo 'REMOVE-WHEN(T-997)' > src/a.md
python3 backlog/tools/check.py
svn add -q src
rc=0; python3 backlog/tools/check.py 2>"$SV/err" || rc=$?; test "$rc" = 1
grep -q 'src/a.sh:1: REMOVE-WHEN(T-999): T-999 is not an open task' "$SV/err"; if grep -q 'T-998\|T-997' "$SV/err"; then exit 1; fi
echo '# plain' > src/a.sh && python3 backlog/tools/check.py
# an executable of the method without svn:executable (added on Windows): check.py names it, setup.sh sets it
svn propdel -q svn:executable .agents/tools/mcp.py
rc=0; python3 backlog/tools/check.py 2>"$SV/err" || rc=$?; test "$rc" = 1 && grep -q '.agents/tools/mcp.py: no svn:executable' "$SV/err"
( source <(sed -n '/^ensure_exec_props()/,/^}/p; /^ensure_exec_bits()/,/^}/p' .agents/tools/setup.sh); ensure_exec_bits | has 'svn:executable set on .agents/tools/mcp.py' )
python3 backlog/tools/check.py && test -z "$(svn status -q .agents)"
# wiki warnings read `svn status`: a changed or removed file a page names, not a change of line endings alone
mkdir -p .wiki/wiki/concepts && printf -- '---\ntitle: X\ntype: concept\n---\nSee `src/c.txt` and `src/d.txt`.\n' > .wiki/wiki/concepts/x.md
printf 'one\ntwo\n' > src/c.txt && printf 'one\n' > src/d.txt && svn add -q src/c.txt src/d.txt .wiki/wiki
svn commit -q -m "src and its page" src .wiki && svn update -q
out=$(python3 .wiki/tools/check.py --staged 2>&1); test -z "$out"
sed -i 's/$/\r/' src/c.txt
out=$(python3 .wiki/tools/check.py --staged 2>&1); [[ $out != *'src/c.txt'* ]]
printf 'one\r\nthree\r\n' > src/c.txt && svn rm -q src/d.txt
out=$(bash .agents/tools/precommit.sh 2>&1); [[ $out == *'src/c.txt changed and no .wiki page is staged'* && $out == *'src/d.txt removed and no .wiki page is staged'* ]]
echo "More." >> .wiki/wiki/concepts/x.md
out=$(python3 .wiki/tools/check.py --staged 2>&1); [[ $out != *'no .wiki page'* ]]
# the removed path comes from the server's log; unreachable, the report is skipped with a note
svn commit -q -m "d.txt goes" src .wiki && svn update -q
python3 .wiki/tools/check.py | has 'x.md: names removed paths: src/d.txt'
mv "$SV/repo" "$SV/repo.off"; python3 .wiki/tools/check.py 2>&1 | has 'removed paths not checked'; mv "$SV/repo.off" "$SV/repo"
cd /; rm -rf "$SV/wc" "$SV/wc2"
# the template's devcontainer in svn: Subversion in the image, ~/.subversion kept on the host, the SVN extension
SD=$(mktemp -d); (cd "$SD" && copier copy --trust --defaults --vcs-ref HEAD --data project_name=svndc --data vcs=svn \
    --data devcontainer=true "$SRC" . >/dev/null
  grep -q ' git subversion sudo ' .devcontainer/Dockerfile
  grep -q 'source=${localEnv:HOME}${localEnv:USERPROFILE}/.subversion-devcontainer,target=/home/user/.subversion,type=bind' .devcontainer/devcontainer.json
  grep -q '"johnstoncode.svn-scm"' .devcontainer/devcontainer.json; if grep -q 'git-graph' .devcontainer/devcontainer.json; then exit 1; fi
  python3 .agents/tools/devcontainer.py --check)
rm -rf "$SD"
# svn_update.py: a project rendered before the svn mode (v0.24.0, git files in svn) moves to HEAD with vcs=svn.
# The script and vcs.py are not in the old version: copied in from the template once (README, SVN projects).
svnadmin create "$SV/repo2"; svn checkout -q "file://$SV/repo2/" "$SV/up"; cd "$SV/up"
copier copy --trust --defaults --vcs-ref v0.24.0 --data project_name=svnold "$SRC" . >/dev/null
echo "# Ours" >> AGENTS.md && sed -i 's/^- Gate (AGENTS.md) before committing.*/- Gate: ours./' AGENTS.workflow.md
svn add -q --force . && svn commit -q -m "v0.24.0" . && svn update -q
test -f .githooks/pre-commit && test ! -e backlog/tools/vcs.py
cp "$SRC/template/backlog/tools/vcs.py" backlog/tools/vcs.py
cp "$SRC/template/.agents/tools/{% if vcs == 'svn' %}svn_update.py{% endif %}" .agents/tools/svn_update.py
python3 .agents/tools/svn_update.py start HEAD --data vcs=svn > "$SV/start.out" 2>/dev/null
W=$(sed -n 's/^svn_update.py: temporary repository: //p' "$SV/start.out"); test -d "$W/.git"
# nothing in the working copy changed yet; a conflict (our line in the section the update replaces) blocks finish
test -z "$(svn status -q)"
grep -qx 'conflict markers: AGENTS.workflow.md' "$SV/start.out"
rc=0; python3 .agents/tools/svn_update.py finish "$W" 2>"$SV/err" || rc=$?; test "$rc" = 1 && grep -q 'unresolved: AGENTS.workflow.md' "$SV/err"
python3 - "$W/AGENTS.workflow.md" <<'EOF'   # resolved in the temporary repository: the template's side
import re, sys
p = sys.argv[1]; s = open(p).read()
s, n = re.subn(r"(?ms)^<{7} [^\n]*\n.*?^={7}\n(.*?)^>{7} [^\n]*\n", r"\1", s)
assert n, "no conflict block"
open(p, "w").write(s)
EOF
# the working copy moved on since start: finish writes nothing
echo "# later" >> backlog/tools/check.py
rc=0; python3 .agents/tools/svn_update.py finish "$W" 2>"$SV/err" || rc=$?; test "$rc" = 1 && grep -q 'changed since start: backlog/tools/check.py' "$SV/err"
test -f .githooks/pre-commit && test -d "$W" && test "$(svn status -q)" = "M       backlog/tools/check.py"
svn revert -q backlog/tools/check.py
mkdir -p "$W/backlog/tools/__pycache__" && touch "$W/backlog/tools/__pycache__/x.pyc"   # a migration's bytecode stays out
python3 .agents/tools/svn_update.py finish "$W" > "$SV/finish.out"
if svn status | has __pycache__; then exit 1; fi
test ! -e "$W" && grep -qx 'A  .agents/tools/svn_update.py' "$SV/finish.out" && grep -qx 'D  .githooks/pre-commit' "$SV/finish.out"
test ! -e .githooks && test ! -e .agents/tools/stale_index.py && grep -q '^vcs: svn$' .copier-answers.yml
svn status | has -x 'D       .githooks/pre-commit' && svn status | has -x 'A       backlog/tools/vcs.py'
tail -1 AGENTS.md | has -x '# Ours' && grep -qx '## Subversion' AGENTS.workflow.md
python3 .agents/tools/mcp.py >/dev/null && python3 .agents/tools/guard.py --write >/dev/null && python3 backlog/tools/stubs.py && python3 backlog/tools/summary.py
svn add -q --force . && bash .agents/tools/precommit.sh
svn commit -q -m "method v0.24.0 -> HEAD, vcs=svn" . && svn update -q && bash .agents/tools/precommit.sh
rc=0; python3 .agents/tools/svn_update.py finish "$SV" 2>/dev/null || rc=$?; test "$rc" = 1   # not one of its folders
cd /; rm -rf "$SV"
echo "template test: OK"
