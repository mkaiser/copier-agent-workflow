#!/usr/bin/env python3
"""Render the agents' MCP configuration from one source, .agents/mcp.json.

The source (project-owned) holds {"mcpServers": {name: server}}; a server is what Claude Code
and Cursor take (`command`/`args`/`env`, or `type: "http"` + `url`/`headers`), plus two keys
only this script reads:
  readOnlyTools  tools of the server that read only: allowed without asking (Claude Code
                 permissions.allow in .claude/settings.json)
  agents         limit the server to these agents (default: all)
Per agent of the copier answer `agents` (.copier-answers.yml):
  claude-code  .mcp.json, and permissions.allow entries mcp__<server>__<tool> for the
               `readOnlyTools` (added only; nothing else in .claude/settings.json changes)
  codex        .codex/config.toml, the block between the copier-agent-workflow markers, first
               in the file as dotted keys (Codex loads a project config only for trusted
               projects)
  cursor       .cursor/mcp.json
  mcp.py            write the project files
  mcp.py --check    exit 1 when a project file differs from its render (gate, precommit)
Runs in its own copy's root (.agents/tools/../..), from any directory. Upstream-owned.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCE = ".agents/mcp.json"
META = ("readOnlyTools", "agents")
BEGIN, END = "# BEGIN copier-agent-workflow mcp (.agents/tools/mcp.py)", "# END copier-agent-workflow mcp"


def agents():
    """the `agents` answer from .copier-answers.yml (block or flow list); default claude-code"""
    try:
        text = open(".copier-answers.yml", encoding="utf-8").read()
    except OSError:
        return ["claude-code"]
    m = re.search(r"^agents:\s*\[(.*?)\]\s*$", text, re.M)
    if m:
        return [x.strip().strip("'\"") for x in m.group(1).split(",") if x.strip()]
    m = re.search(r"^agents:\s*\n((?:\s*-\s*.+\n?)+)", text, re.M)
    if m:
        return [re.sub(r"^\s*-\s*", "", x).strip().strip("'\"") for x in m.group(1).splitlines() if x.strip()]
    return ["claude-code"]


def servers_for(source, agent):
    out = {}
    for name, s in source.get("mcpServers", {}).items():
        if agent in (s.get("agents") or [agent]):
            out[name] = {k: v for k, v in s.items() if k not in META}
    return out


def dump(obj):
    return json.dumps(obj, indent=2, ensure_ascii=False) + "\n"


def toml_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, list):
        return "[" + ", ".join(toml_value(x) for x in v) + "]"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{json.dumps(k)} = {toml_value(x)}" for k, x in v.items()) + " }"
    return json.dumps(str(v), ensure_ascii=False)


def codex_block(servers):
    """dotted keys (no table header), so the block can stand at the top of config.toml and
    root keys written after it stay root keys"""
    lines = [BEGIN]
    for name, s in servers.items():
        for key in ("command", "args", "env", "url", "headers"):
            if s.get(key) is not None:
                lines.append(f"mcp_servers.{json.dumps(name)}.{'http_headers' if key == 'headers' else key}"
                             f" = {toml_value(s[key])}")
    lines.append(END)
    return "\n".join(lines) + "\n"


def with_block(old, block):
    """the block first in the file (dotted keys must precede every table), the rest kept"""
    rest = re.sub(re.escape(BEGIN) + r".*?" + re.escape(END) + r"\n?", "", old or "", count=1, flags=re.S)
    rest = rest.lstrip("\n")
    return block + ("\n" + rest if rest.strip() else "")


def claude_settings(old_text, source):
    """.claude/settings.json with the source's read-only tools added to permissions.allow.
    Only adds: entries already there (the project's own, or of a tool no longer read-only)
    stay; remove those by hand."""
    data = json.loads(old_text) if old_text and old_text.strip() else {}
    allow = list(data.get("permissions", {}).get("allow", []))
    for name, s in source.get("mcpServers", {}).items():
        if "claude-code" in (s.get("agents") or ["claude-code"]):
            allow += [e for e in (f"mcp__{name}__{t}" for t in s.get("readOnlyTools", [])) if e not in allow]
    if allow or "allow" in data.get("permissions", {}):
        data.setdefault("permissions", {})["allow"] = allow
    return dump(data)



def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def renders(source):
    """{path: new text} of the project files"""
    out, chosen = {}, agents()
    if "claude-code" in chosen:
        out[".mcp.json"] = dump({"mcpServers": servers_for(source, "claude-code")})
        out[".claude/settings.json"] = claude_settings(read(".claude/settings.json"), source)
    if "cursor" in chosen:
        out[".cursor/mcp.json"] = dump({"mcpServers": servers_for(source, "cursor")})
    if "codex" in chosen:
        out[".codex/config.toml"] = with_block(read(".codex/config.toml"), codex_block(servers_for(source, "codex")))
    return out



def main(argv):
    os.chdir(ROOT)
    if not os.path.exists(SOURCE):
        print(f"mcp.py: no {SOURCE}, nothing to render", file=sys.stderr)
        return 0
    source = json.loads(read(SOURCE))
    stale = []
    for path, text in renders(source).items():
        if read(path) == text:
            continue
        if "--check" in argv:
            stale.append(path)
            continue
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"mcp.py: wrote {path}")
    if stale:
        print(f"mcp.py: {', '.join(stale)} differ from {SOURCE}: run python3 .agents/tools/mcp.py", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
