"""Guard module: no commit around the hooks (AGENTS.workflow.md, Git).

Blocks shell commands that skip or replace the method's git hooks: `--no-verify` (or an
abbreviation git accepts) on a git command that has it (commit, push, merge, am, ...),
`git commit -n`, `git commit-tree`, `git update-ref`, `git -c core.hooksPath=...`, and
`git config` changing or unsetting core.hooksPath (setup.sh sets it to .githooks).
A command is split where the shell splits it, quotes respected: commit messages, quoted
arguments and heredoc bodies are text, never checked; a subshell, a command substitution and
a continued line are commands. A command substitution inside double quotes is text too.
Upstream-owned (copier-agent-workflow); loaded by .agents/tools/guard.py.
"""
import re

# a heredoc's body goes, the rest of its opening line stays (`cat <<EOF > f; git commit -n`)
HEREDOC = re.compile(r"(?ms)<<-?[ \t]*(['\"]?)(\w+)\1([^\n]*)\n.*?^[ \t]*\2[ \t]*$")
# options of git commit that take the next token as their value (the message among them)
COMMIT_VALUE_LONG = {"--message", "--file", "--author", "--date", "--template", "--reuse-message",
                     "--reedit-message", "--fixup", "--squash", "--cleanup", "--trailer", "--pathspec-from-file"}
COMMIT_VALUE_SHORT = set("mFCct")
# short options of git commit with an optional value attached (-uno, -S<keyid>): its letters are no flags
COMMIT_ATTACHED_SHORT = set("uS")
GIT_VALUE_OPTS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}
# subcommands without a --no-verify of their own, whose arguments are search text or revisions
NO_VERIFY_FREE = {"grep", "log", "show", "diff", "blame", "shortlog", "rev-list", "help", "tag", "notes", "stash"}
# commands whose arguments are text: `echo git commit-tree is blocked`, `grep -v git commit -n`
TEXT_COMMANDS = {"echo", "printf", "grep", "egrep", "fgrep", "rg"}
SEPARATORS = set(";|&\n()`")


def _segments(cmd):
    """the commands of a shell text, each a list of words with the quotes removed: split at an
    unquoted ; | & newline ( ) or backtick; a backslash-newline joins lines; # starts a comment"""
    segments, words, cur, quote, word = [], [], [], None, False
    i, n = 0, len(cmd)

    def end_word():
        nonlocal cur, word
        if word:
            words.append("".join(cur))
        cur, word = [], False

    while i < n:
        c = cmd[i]
        if quote == "'":
            if c == "'":
                quote = None
            else:
                cur.append(c)
        elif quote == '"':
            if c == '"':
                quote = None
            elif c == "\\" and cmd[i + 1:i + 2] in ('"', "\\", "$", "`", "\n"):
                i += 1
                if cmd[i] != "\n":
                    cur.append(cmd[i])
            else:
                cur.append(c)
        elif c in "'\"":
            quote, word = c, True
        elif c == "\\" and i + 1 < n:
            i += 1
            if cmd[i] != "\n":
                cur.append(cmd[i])
                word = True
        elif c in " \t\r":
            end_word()
        elif c == "#" and not word:
            while i + 1 < n and cmd[i + 1] != "\n":
                i += 1
        elif c in SEPARATORS:
            end_word()
            segments.append(words)
            words = []
        else:
            cur.append(c)
            word = True
        i += 1
    end_word()
    segments.append(words)
    return [s for s in segments if s]


def _no_verify(t):
    """--no-verify or an abbreviation git takes for it (not --no-verify-signatures, --no-verbose)"""
    return len(t) >= 6 and "--no-verify".startswith(t)


def _commit_skips_hook(args):
    i = 0
    while i < len(args):
        t = args[i]
        if t == "--":
            return False
        if t.startswith("--"):
            if _no_verify(t):
                return True
            if t in COMMIT_VALUE_LONG:
                i += 1
        elif t.startswith("-") and len(t) > 1:
            for j, ch in enumerate(t[1:]):
                if ch == "n":
                    return True
                if ch in COMMIT_ATTACHED_SHORT:
                    break
                if ch in COMMIT_VALUE_SHORT:
                    if j == len(t) - 2:
                        i += 1  # the value is the next token
                    break
        i += 1
    return False


def _config_changes_hooks(args):
    """git config (old and `get|set|unset|list` syntax) leaving core.hooksPath other than .githooks"""
    words = [a for a in args if not a.startswith("-")]
    action = words[0] if words and words[0] in ("get", "set", "unset", "list") else None
    values = [w for w in words[1 if action else 0:] if w.lower() != "core.hookspath"]
    if action in ("get", "list"):
        return False
    return (action == "unset" or "--unset" in args or "--unset-all" in args
            or any(v.rstrip("/") not in (".githooks", "./.githooks") for v in values))


def _check_git(tokens):
    """reason if this git invocation (tokens after 'git') goes around the hooks"""
    i = 0
    while i < len(tokens) and tokens[i].startswith("-"):
        t = tokens[i]
        if t == "-c" and i + 1 < len(tokens) and tokens[i + 1].lower().startswith("core.hookspath"):
            return "git -c core.hooksPath replaces the method's hooks"
        if t.lower().startswith("-ccore.hookspath") or t.lower().startswith("--config-env=core.hookspath"):
            return "git -c core.hooksPath replaces the method's hooks"
        i += 2 if t in GIT_VALUE_OPTS else 1
    if i >= len(tokens):
        return None
    sub, args = tokens[i], tokens[i + 1:]
    if sub in ("commit-tree", "update-ref"):
        return f"git {sub} makes a commit or moves a ref without the hooks"
    if sub == "commit":
        return "git commit -n / --no-verify skips the pre-commit hook" if _commit_skips_hook(args) else None
    options = args[:args.index("--")] if "--" in args else args
    if sub not in NO_VERIFY_FREE and any(_no_verify(a) for a in options):
        return f"git {sub} --no-verify skips the hooks"
    if sub == "config" and any(a.lower() == "core.hookspath" for a in args) and _config_changes_hooks(args):
        return "core.hooksPath must stay .githooks (setup.sh sets it)"
    return None


def _name(token):
    return re.split(r"[/\\]", token)[-1].lower()


def check_command(cmd):
    for tokens in _segments(HEREDOC.sub(r"\3", cmd)):
        if _name(tokens[0]) in TEXT_COMMANDS:
            continue
        for k, t in enumerate(tokens):
            if _name(t) in ("git", "git.exe"):
                why = _check_git(tokens[k + 1:])
                if why:
                    return why
                break
        # a command handed to another shell: bash -c "git commit -n ...", eval "..."
        for k, t in enumerate(tokens[:-1]):
            name = _name(t)
            if (name in ("bash", "sh", "zsh", "dash") and re.fullmatch(r"-\w*c\w*", tokens[k + 1]) and k + 2 < len(tokens)) \
                    or name == "eval":
                why = check_command(tokens[k + 2] if name != "eval" else " ".join(tokens[k + 1:]))
                if why:
                    return why
    return None


def check(call):
    for cmd in call.commands():
        why = check_command(cmd)
        if why:
            return why + " - never commit around the hook (AGENTS.workflow.md, Git): fix what the check reports"
    return None


CASES = [
    ("Bash", {"command": "git commit --no-verify -m x"}, True),
    ("Bash", {"command": "git commit -qnm x"}, True),
    ("Bash", {"command": "git commit -n"}, True),
    ("Bash", {"command": "git -C sub commit --no-verify"}, True),
    ("Bash", {"command": "git -c core.hooksPath=/dev/null commit -m x"}, True),
    ("Bash", {"command": "git push --no-verify origin main"}, True),
    ("Bash", {"command": "git commit-tree HEAD^{tree} -m x"}, True),
    ("Bash", {"command": "git update-ref refs/heads/main abc"}, True),
    ("Bash", {"command": "git config core.hooksPath /tmp/none"}, True),
    ("Bash", {"command": "git config --unset core.hooksPath"}, True),
    ("Bash", {"command": "bash -c \"git commit -n -m x\""}, True),
    ("run_commands", {"commands": ["ls", "git commit --no-verify"]}, True),
    ("Bash", {"command": "make && git commit -n"}, True),
    ("Bash", {"command": "git commit -m 'never use --no-verify'"}, False),
    ("Bash", {"command": "git commit -m \"git commit -n is blocked\""}, False),
    ("Bash", {"command": "git commit -q -F \"$MSG\""}, False),
    ("Bash", {"command": "git commit -F - <<'EOF'\nno --no-verify here\ngit commit -n\nEOF"}, False),
    ("Bash", {"command": "git commit -nm"}, True),
    ("Bash", {"command": "git commit -mn"}, False),
    ("Bash", {"command": "git config core.hooksPath .githooks"}, False),
    ("Bash", {"command": "git config --get core.hooksPath"}, False),
    ("Bash", {"command": "git log -n 3"}, False),
    ("Bash", {"command": "git push -n origin main"}, False),
    ("Bash", {"command": "grep -rn -- --no-verify docs/"}, False),
    ("Read", {"file_path": "docs/no-verify.md"}, False),
    # split where the shell splits: subshell, substitution, continued line, a flag after a heredoc message
    ("Bash", {"command": "(cd sub && git commit -m x --no-verify)"}, True),
    ("Bash", {"command": "out=$(git commit --no-verify -m x)"}, True),
    ("Bash", {"command": "git commit -m x \\\n  --no-verify"}, True),
    ("Bash", {"command": "git commit \\\n  -n -m x"}, True),
    ("Bash", {"command": "git commit -m \"$(cat <<'EOF'\nsubject\nEOF\n)\" --no-verify"}, True),
    ("Bash", {"command": "cat <<EOF > f; git commit -n\nbody\nEOF"}, True),
    ("Bash", {"command": "git commit -m x --no-verif"}, True),
    ("Bash", {"command": "git.exe commit --no-verify -m x"}, True),
    ("Bash", {"command": "git config unset core.hooksPath"}, True),
    # quoted text is text, whatever it holds
    ("Bash", {"command": "git commit -m \"fix -n handling; more\""}, False),
    ("Bash", {"command": "git commit -m \"add --no-verify guard\n\nbody text\""}, False),
    ("Bash", {"command": "git commit -m subject -m \"body; see git update-ref docs\""}, False),
    ("Bash", {"command": "git tag -a v1 -m \"x; never git commit -n\""}, False),
    ("Bash", {"command": "git grep -n -e --no-verify"}, False),
    ("Bash", {"command": "git log --all --oneline --grep \"--no-verify\""}, False),
    ("Bash", {"command": "git merge --no-verify-signatures topic"}, False),
    ("Bash", {"command": "git config get core.hooksPath"}, False),
    ("Bash", {"command": "git config set core.hooksPath .githooks/"}, False),
    ("Bash", {"command": "git commit -m x -uno"}, False),
    ("Bash", {"command": "echo git commit-tree is blocked"}, False),
    ("Bash", {"command": "grep -rn x . | grep -v git commit-tree"}, False),
]
