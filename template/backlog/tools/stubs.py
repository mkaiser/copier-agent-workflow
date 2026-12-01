#!/usr/bin/env python3
"""Write the discovery stubs of the skills.

Agents find skills only in fixed places: .agents/skills/<name>/SKILL.md (Agent Skills: Codex,
Cursor, Gemini) and .claude/skills/<name>/SKILL.md (Claude Code). A stub there carries the
skill's frontmatter and a pointer to it; check.py fails on a missing or drifted stub.
  - backlog/skills/<name>/SKILL.md (the backlog's own skills, so the backlog stays one
    folder): stubs in both places.
  - each folder of `skill_dirs` in backlog/config.yml (skills of a layer vendored into this
    repository, e.g. a shared subtree or submodule: `skill_dirs: [shared/.agents/skills]`):
    stubs in both places, unless it is a stub itself or the project has a skill of that name
    of its own.
  - .agents/skills/<name>/SKILL.md that is not a stub (the template's recurring skills, the
    project's own): its Claude Code stub in .claude/skills/.
Runs in its own copy's root (backlog/tools/../..); run after adding a skill or changing a
skill's frontmatter, and once after copying backlog/ into another project.
"""
import glob
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import backlog_files as bf  # noqa: E402

STUB_DIRS = (".agents/skills", ".claude/skills")


def write(stub, text):
    old = open(stub, encoding="utf-8").read() if os.path.exists(stub) else None
    if old != text:
        os.makedirs(os.path.dirname(stub), exist_ok=True)
        with open(stub, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"wrote {stub}")


def frontmatter(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    m = re.match(r"---\n.*?\n---\n", text, re.S)
    return (m.group(0) if m else None), text


def main():
    bf.chdir_root()
    skill_dirs = [d.rstrip("/") for d in bf.config().get("skill_dirs", []) or []]
    files = {}
    for d in ["backlog/skills", ".agents/skills", *skill_dirs]:
        for p in glob.glob(f"{d}/*/SKILL.md"):
            with open(p, encoding="utf-8") as f:
                files[p] = f.read()
    canon_of = bf.skill_canons(files, skill_dirs)
    for name, canon in canon_of.items():
        fm, _ = frontmatter(canon)
        if fm is None:
            print(f"stubs.py: {canon} has no frontmatter, skipped", file=sys.stderr)
            continue
        for d in STUB_DIRS:
            write(f"{d}/{name}/SKILL.md", fm + f"\nStub: follow `{canon}`.\n")
    for canon in sorted(glob.glob(".agents/skills/*/SKILL.md")):
        name = canon.split("/")[-2]
        fm, text = frontmatter(canon)
        if name in canon_of or fm is None or bf.is_stub(text):
            continue
        write(f".claude/skills/{name}/SKILL.md", fm + f"\nClaude Code stub: follow `{canon}`.\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
