#!/usr/bin/env bash
# Copy the template into an empty repo, create tasks with the Backlog.md CLI, and require the
# backlog validator to pass. Needs copier and the `backlog` CLI on PATH.
set -euo pipefail
SRC=$(cd "$(dirname "$0")/.." && pwd)
DST=$(mktemp -d)
trap 'rm -rf "$DST"' EXIT
cd "$DST"
git init -q -b main
git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo "$SRC" . >/dev/null
python3 backlog/tools/stubs.py
backlog task create "First task" -m Next -l infra,agent -d "Do the first thing." --plain >/dev/null
backlog task create "Second task" -m Next -l repo,person --dep T-001 -d "Then the second." --plain >/dev/null
python3 backlog/tools/derive.py
python3 backlog/tools/summary.py
git add -A && git commit -qm init
python3 backlog/tools/check.py
python3 backlog/tools/check.py --staged
python3 backlog/tools/next.py
grep -q '^| \[T-002 (Second task)\].*| Blocked | 1 |' backlog/SUMMARY.md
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
python3 backlog/tools/stubs.py | (! grep -q .)   # the template's own stubs are already current
# Without the Backlog.md CLI (CI), check.py skips doctor and still checks the rest.
PATH=$(dirname "$(command -v python3)"):/usr/bin:/bin python3 backlog/tools/check.py 2>&1 | grep -q 'doctor skipped'
# An existing AGENTS.md is kept; its skeleton is written beside it.
U=$(mktemp -d); trap 'rm -rf "$DST" "$U"' EXIT
cd "$U"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
echo "# Ours" > AGENTS.md; git add -A; git commit -qm init
copier copy --trust --defaults --overwrite --vcs-ref HEAD --data project_name=demo "$SRC" . >/dev/null
grep -qx '# Ours' AGENTS.md && test -f .agents/AGENTS.skeleton.md
# An update from the first version refreshes backlog/AGENTS.md, keeps the project's AGENTS.md.
V=$(mktemp -d); trap 'rm -rf "$DST" "$U" "$V"' EXIT
cd "$V"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref v0.1.0 --data project_name=demo "$SRC" . >/dev/null
echo "# Ours" >> AGENTS.md; git add -A; git commit -qm v1
copier update --trust --defaults --vcs-ref HEAD >/dev/null
cmp -s backlog/AGENTS.md "$SRC/template/backlog/AGENTS.md" && tail -1 AGENTS.md | grep -qx '# Ours'
test ! -e AGENTS.general.md
# ... and drops the skills under their old names.
test ! -e .agents/skills/port-method && test ! -e .claude/skills/close-session
test -f .agents/skills/copier-agent-workflow-method-update/SKILL.md
echo "template test: OK"
