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
# v0.4.0: the shipped pre-commit hook renders SUMMARY.md into the commit.
N=$(mktemp -d); trap 'rm -rf "$DST" "$U" "$V" "$N"' EXIT
cd "$N"; git init -q -b main; git config user.email test@example.invalid; git config user.name test
copier copy --trust --defaults --vcs-ref HEAD --data project_name=demo --data 'skill_dirs=[shared/.agents/skills]' "$SRC" . >/dev/null
test -x .githooks/pre-commit
grep -q '^skill_dirs: \["shared/.agents/skills"\]' backlog/config.yml
git config core.hooksPath .githooks
backlog task create "Hooked task" -m Next -l infra,agent -d "Commit it." --plain >/dev/null
python3 backlog/tools/derive.py >/dev/null
# skill_dirs: a vendored layer's skill gets stubs in both places; check.py accepts them.
mkdir -p shared/.agents/skills/shared-skill
printf -- '---\nname: shared-skill\ndescription: A skill of the vendored layer.\n---\n\nBody.\n' > shared/.agents/skills/shared-skill/SKILL.md
python3 backlog/tools/stubs.py >/dev/null
grep -q 'Stub: follow `shared/.agents/skills/shared-skill/SKILL.md`' .agents/skills/shared-skill/SKILL.md
grep -q 'Stub: follow `shared/.agents/skills/shared-skill/SKILL.md`' .claude/skills/shared-skill/SKILL.md
# A stub whose skill is gone is reported.
mkdir -p .agents/skills/gone && printf -- '---\nname: gone\ndescription: x\n---\n\nStub: follow `shared/.agents/skills/gone/SKILL.md`.\n' > .agents/skills/gone/SKILL.md
{ python3 backlog/tools/check.py 2>&1 || true; } | grep -q 'agents/skills/gone/SKILL.md: stub of a skill that no longer exists'
rm -r .agents/skills/gone
git add -A && git commit -qm "with hook"
git show HEAD:backlog/SUMMARY.md | grep -q 'T-001 (Hooked task)'
python3 backlog/tools/summary.py && python3 backlog/tools/check.py
# A nested copy (a vendored layer on the method) checks itself from any directory.
mkdir -p "$N/shared" && cd "$N/shared"
copier copy --trust --defaults --vcs-ref HEAD --data project_name=shared "$SRC" . >/dev/null
backlog task create "Shared task" -m Next -l infra,agent -d "In the nested copy." --plain >/dev/null
cd "$N"
python3 shared/backlog/tools/stubs.py >/dev/null
python3 shared/backlog/tools/derive.py >/dev/null
python3 shared/backlog/tools/summary.py
python3 shared/backlog/tools/check.py
git add shared && python3 shared/backlog/tools/summary.py --staged && python3 shared/backlog/tools/check.py --staged
git diff --cached --name-only | grep -qx 'shared/backlog/SUMMARY.md'
python3 backlog/tools/check.py --staged
git reset -q
# Wiki check: a named folder covers its direct files only; the method's own files never warn.
mkdir -p .wiki/wiki/concepts src/deep
printf -- '---\ntitle: X\ntype: concept\n---\nSee `src/` and `backlog/`.\n' > .wiki/wiki/concepts/x.md
echo a > src/a.txt; echo b > src/deep/b.txt; git add .wiki src && git commit -qm wiki --no-verify
echo a2 > src/a.txt; git add src/a.txt
python3 .wiki/tools/check.py --staged 2>&1 | grep -q 'src/a.txt changed'
git reset -q; echo b2 > src/deep/b.txt; git add src/deep/b.txt
if python3 .wiki/tools/check.py --staged 2>&1 | grep -q 'changed and no .wiki page'; then exit 1; fi
git reset -q; python3 backlog/tools/summary.py; git add backlog
test -z "$(python3 .wiki/tools/check.py --staged 2>&1)"
git reset -q
echo "template test: OK"
