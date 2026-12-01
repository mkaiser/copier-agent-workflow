"""Read Backlog.md task, draft and milestone files from the worktree or the git index.

Stdlib only. The frontmatter subset Backlog.md writes: `key: value`, `key: []`,
`key: [a, b]`, and block lists (`key:` followed by `  - item` lines); values plain,
'single' or "double" quoted.
"""
import json
import os
import re
import subprocess

BACKLOG = "backlog"
# The repository (or nested copy) this backlog belongs to: backlog/tools/.. /.. . Every tool
# chdirs there first, so it checks its own copy from any working directory, also a copy
# vendored in a subfolder of a larger repository (subtree, submodule).
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def chdir_root():
    os.chdir(ROOT)


def git_prefix():
    """ROOT relative to the git toplevel ('' at the top, 'sub/' in a nested copy): paths
    git takes from the toplevel (update-index --cacheinfo) need it."""
    return _git("rev-parse", "--show-prefix").strip()
SECTION = re.compile(r"<!-- SECTION:DESCRIPTION:BEGIN -->\n(.*?)\n<!-- SECTION:DESCRIPTION:END -->", re.S)


def _scalar(v):
    v = v.strip()
    if len(v) >= 2 and v[0] == v[-1] == '"':
        return json.loads(v)
    if len(v) >= 2 and v[0] == v[-1] == "'":
        return v[1:-1].replace("''", "'")
    return v


def _flow_list(v):
    inner = v.strip()[1:-1].strip()
    if not inner:
        return []
    return [_scalar(x) for x in re.findall(r'"(?:[^"\\]|\\.)*"|\'(?:[^\']|\'\')*\'|[^,]+', inner)]


def parse(text):
    """-> (frontmatter dict, body str). Raises ValueError on a missing frontmatter."""
    m = re.match(r"---\n(.*?)\n---\n?(.*)", text, re.S)
    if not m:
        raise ValueError("no frontmatter")
    fm, key = {}, None
    for line in m.group(1).split("\n"):
        if not line.strip():
            continue
        item = re.match(r"^\s+-\s*(.*)$", line)
        if item and key is not None:
            fm.setdefault(key, [])
            if not isinstance(fm[key], list):
                raise ValueError(f"{key}: list item under a scalar")
            fm[key].append(_scalar(item.group(1)))
            continue
        kv = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if not kv:
            raise ValueError(f"unparsed frontmatter line: {line!r}")
        key, val = kv.group(1), kv.group(2)
        if val == "":
            fm[key] = []
        elif val.startswith("["):
            fm[key] = _flow_list(val)
        else:
            fm[key] = _scalar(val)
    return fm, m.group(2)


def description(body):
    m = SECTION.search(body)
    return m.group(1).strip() if m else ""


def _git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def staged_blobs(*pathspecs):
    """{path: text} of every staged file under the pathspecs, in two git calls (one per file
    is far too slow on WSL)."""
    entries = []
    for line in _git("ls-files", "-s", "--", *pathspecs).splitlines():
        meta, path = line.split("\t", 1)
        entries.append((path, meta.split()[1]))
    if not entries:
        return {}
    out = subprocess.run(["git", "cat-file", "--batch"],
                         input=("\n".join(o for _, o in entries) + "\n").encode(),
                         capture_output=True, check=True).stdout
    result, pos = {}, 0
    for path, _ in entries:
        nl = out.index(b"\n", pos)
        size = int(out[pos:nl].split()[2])
        result[path] = out[nl + 1:nl + 1 + size].decode("utf-8", errors="replace")
        pos = nl + 1 + size + 1
    return result


def read_files(subdir, staged=False):
    """{path: text} for backlog/<subdir>/*.md, from the worktree or the index
    (GIT_INDEX_FILE is honoured, so a temp-index commit sees only what it stages)."""
    prefix = f"{BACKLOG}/{subdir}/"
    out = {}
    if staged:
        for path, text in staged_blobs(prefix).items():
            if path.endswith(".md") and "/" not in path[len(prefix):]:
                out[path] = text
    else:
        d = prefix.rstrip("/")
        if os.path.isdir(d):
            for f in sorted(os.listdir(d)):
                if f.endswith(".md"):
                    with open(os.path.join(d, f), encoding="utf-8") as fh:
                        out[os.path.join(d, f)] = fh.read()
    return out


def load(subdir, staged=False):
    """[(path, frontmatter, body)] for the files of one Backlog.md folder."""
    items = []
    for path, text in read_files(subdir, staged).items():
        fm, body = parse(text)
        items.append((path, fm, body))
    return items


def config(staged=False):
    path = f"{BACKLOG}/config.yml"
    text = _git("show", f":./{path}") if staged else open(path, encoding="utf-8").read()
    cfg = {}
    for line in text.splitlines():
        kv = re.match(r"^([a-z_]+):\s*(.*)$", line)
        if kv:
            v = kv.group(2)
            cfg[kv.group(1)] = _flow_list(v) if v.startswith("[") else _scalar(v)
    return cfg


STUB_BODY = re.compile(r"\A---\n.*?\n---\n\s*(?:Claude Code stub|Stub): follow `[^`]+`[^\n]*\s*\Z", re.S)


def is_stub(text):
    """True for a discovery stub (frontmatter plus one 'Stub: follow `...`' line)."""
    return bool(STUB_BODY.match(text or ""))


def skill_canons(files, skill_dirs):
    """{name: canonical SKILL.md} of the skills that get stubs in .agents/skills and
    .claude/skills. files: {path: text} holding backlog/skills, .agents/skills and the
    skill_dirs folders. Order: backlog/skills, then each skill_dirs folder; a skill_dirs
    entry is skipped when it is a stub itself or the project has a skill of that name of its
    own (a real one in .agents/skills)."""
    def names(d):
        return sorted({p.split("/")[-2] for p in files if p.startswith(d + "/") and p.endswith("/SKILL.md")
                       and p.count("/") == d.count("/") + 2})
    own = {n for n in names(".agents/skills") if not is_stub(files.get(f".agents/skills/{n}/SKILL.md"))}
    out = {n: f"backlog/skills/{n}/SKILL.md" for n in names("backlog/skills")}
    for d in skill_dirs:
        d = d.rstrip("/")
        for n in names(d):
            canon = f"{d}/{n}/SKILL.md"
            if n not in out and n not in own and not is_stub(files[canon]):
                out[n] = canon
    return out


def task_num(task_id):
    m = re.match(r"^T-(\d+)$", str(task_id), re.I)
    return int(m.group(1)) if m else None


BLOCKING_MILESTONES = ("Blocker", "Decision")


def blocked_reasons(fm, tasks, milestone_titles):
    """Why a task is not ready to tackle (empty = ready): an open task dependency, a
    `requires:` need, or a milestone that waits outside the repo or on the maintainer.
    tasks: {id: frontmatter} of the open tasks; milestone_titles: {milestone id: title}."""
    why = [d for d in fm.get("dependencies", []) or []
           if d in tasks and tasks[d].get("status") != "Done"]
    why += list(fm.get("requires", []) or [])
    title = milestone_titles.get(fm.get("milestone"), "")
    if title in BLOCKING_MILESTONES:
        why.append(f"milestone {title}")
    return why


def _closure(start, edges):
    seen, todo = set(), list(edges.get(start, ()))
    while todo:
        n = todo.pop()
        if n not in seen and n != start:
            seen.add(n)
            todo.extend(edges.get(n, ()))
    return seen


def waits_on(tid, tasks):
    """Open tasks that must be done before `tid`, through the whole dependency chain."""
    edges = {t: [d for d in fm.get("dependencies", []) or []
                 if d in tasks and tasks[d].get("status") != "Done"] for t, fm in tasks.items()}
    return _closure(tid, edges)


def unblocks(tid, tasks):
    """Open tasks that wait on `tid`, directly or through others."""
    rev = {}
    for t, fm in tasks.items():
        for d in fm.get("dependencies", []) or []:
            rev.setdefault(d, []).append(t)
    return _closure(tid, rev)
