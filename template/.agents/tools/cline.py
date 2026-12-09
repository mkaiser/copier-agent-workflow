#!/usr/bin/env python3
"""Cline's state in the container: its hooks kept on, its API provider shared (agent `cline`).

    python3 .agents/tools/cline.py      (setup.sh runs it when `agents` holds cline)

- Hooks: Cline runs `.clinerules/hooks/PreToolUse` (the agent guard, guard.py --write) only while
  its setting "Enable Hooks" is on. Unset means on (Cline 4.x: `hooksEnabled` in
  ~/.cline/data/globalState.json, read as `value ?? true`); turning it off stores `false`. That
  stored `false` is removed here (a backup first), so every container start turns the guard back
  on. A running Cline keeps its in-memory value until the window reloads.
- API provider (URL, key, model): the devcontainer sets CLINE_PROVIDER_SETTINGS_PATH to
  providers.json in the host's ~/.cline/devcontainer/shared (a bind mount at ~/.cline-shared), so every container shares one file
  and Cline writes changes made in its UI there. A missing shared file is seeded once from this
  container's ~/.cline/data/settings/providers.json; a single provider without
  `lastUsedProvider` gets it (a fresh container has no globalState to pick one). A file still
  holding init-host's placeholders is reported. The key is never printed.
Stdlib only. Upstream-owned.
"""
import json
import os
import shutil
import sys

STATE = os.path.expanduser("~/.cline/data/globalState.json")
LOCAL = os.path.expanduser("~/.cline/data/settings/providers.json")
PLACEHOLDERS = ("PUT-API-KEY-HERE", "PUT-MODEL-ID-HERE", "llm.example.invalid")


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def write_private(path, data):
    """JSON readable by the user only, replaced in one step (other containers read the same file)"""
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, path)


def hooks_on(path=STATE):
    """drop a stored hooksEnabled=false; True when the file was changed"""
    state = read_json(path)
    if state is None or state.get("hooksEnabled") is not False:
        return False  # no Cline state yet, or hooks on
    shutil.copy2(path, f"{path}.bak")
    del state["hooksEnabled"]
    with open(path, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2, ensure_ascii=False)
    return True


def mounted(d):
    try:
        with open("/proc/mounts", encoding="utf-8") as f:
            return any(line.split()[1] == d for line in f if len(line.split()) > 1)
    except OSError:
        return True  # no /proc (not Linux): nothing to tell


def provider_shared(shared=None, local=LOCAL):
    """seed and check the shared providers.json; the lines to print"""
    shared = shared if shared is not None else os.environ.get("CLINE_PROVIDER_SETTINGS_PATH", "").strip()
    if not shared:
        return ["[cline] CLINE_PROVIDER_SETTINGS_PATH not set - the API provider is per container (rebuild with"
                " the current devcontainer.json)"]
    d = os.path.dirname(shared)
    if not os.path.isdir(d):
        return [f"[cline] WARNING: {d} missing - the host mount (~/.cline/devcontainer/shared) is not there"]
    out = [] if mounted(d) else [f"[cline] WARNING: {d} is no host mount - the API provider is per container"]
    data = read_json(shared)
    seeded = False
    if data is None:
        seed = read_json(local) if os.path.realpath(local) != os.path.realpath(shared) else None
        if not (seed and seed.get("providers")):
            return out + [f"[cline] no API provider in {shared} yet - set it once in Cline (Settings > API"
                          " Provider) or in the file on the host; every container then uses it"]
        data, seeded = seed, True
        out.append(f"[cline] seeded {shared} from {local}")
    providers = data.get("providers") or {}
    if not data.get("lastUsedProvider") and len(providers) == 1:
        data["lastUsedProvider"] = next(iter(providers))
        seeded = True
        out.append(f"[cline] lastUsedProvider set to {data['lastUsedProvider']}")
    if seeded:
        write_private(shared, data)
    name = data.get("lastUsedProvider") or ""
    used = (providers.get(name) or {}).get("settings") or {}
    if any(p in json.dumps(used) for p in PLACEHOLDERS):
        out.append(f"[cline] WARNING: {shared} still holds placeholders - fill in baseUrl, apiKey and model on the"
                   " host (~/.cline/devcontainer/shared/providers.json), then reload the window")
    else:
        out.append(f"[cline] API provider from {shared}: {name or '-'} {used.get('baseUrl') or '-'}"
                   f" model {used.get('model') or '-'}")
    return out


def main():
    for line in provider_shared():
        print(line)
    if hooks_on():
        print(f"[cline] 'Enable Hooks' was off - turned back on in {STATE} (the agent guard needs it);"
              " reload the window if Cline is running")
    return 0


if __name__ == "__main__":
    sys.exit(main())
