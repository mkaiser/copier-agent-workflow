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
echo "template test: OK"
