#!/bin/bash
# Installs NotchPeek into Claude Code in one step:
#   - toast and chip hooks (task finished, approval needed, name of the tool in use)
#   - the status line for the 5-hour and weekly quota
# Everything goes through one script: ~/.claude/notchpeek.py
#
# Safe to run repeatedly. Your existing hooks and status line are NOT lost:
# other hooks are left alone, and the old status line is wrapped so it looks the same.
# An old install (NotchQuota: notchquota.py, notchquota-hook.py, notchquota-statusline.sh)
# is migrated automatically and its old files are cleaned up.
# settings.json is backed up first to settings.json.bak-notchpeek.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.claude/notchpeek.py"
SETTINGS="$HOME/.claude/settings.json"

mkdir -p "$HOME/.claude"
cp "$HERE/notchpeek.py" "$DEST"
chmod +x "$DEST"
[ -f "$SETTINGS" ] && cp "$SETTINGS" "$SETTINGS.bak-notchpeek"

/usr/bin/python3 - "$SETTINGS" "$DEST" <<'PY'
import sys, json, shlex
path, script = sys.argv[1], sys.argv[2]
try:
    s = json.load(open(path))
except Exception:
    s = {}

MARKS = ("notchpeek", "notchquota")                  # current name and old name (NotchQuota)
def is_ours(cmd):
    return any(m in (cmd or "") for m in MARKS)

# ---- Hooks ----
hooks = s.setdefault("hooks", {})
# (Claude Code event name, script argument, matcher or None)
wanted = [
    ("UserPromptSubmit", "start", None),
    ("PreToolUse", "pretool", "*"),
    ("PostToolUse", "tool", "*"),
    ("Notification", "notify", None),
    ("Stop", "stop", None),
    ("SessionEnd", "end", None),
]

def ours(group):
    return any(is_ours(h.get("command")) for h in group.get("hooks", []))

for event in list(hooks.keys()):                      # remove our old entries from any event
    kept = [g for g in hooks[event] if not ours(g)]
    if kept:
        hooks[event] = kept
    else:
        del hooks[event]
for event, arg, matcher in wanted:
    group = {"hooks": [{"type": "command", "command": f"{script} {arg}", "timeout": 5}]}
    if matcher:
        group["matcher"] = matcher
    hooks.setdefault(event, []).append(group)

# ---- Status line ----
sl = s.get("statusLine") or {}
cur = sl.get("command", "")
orig = ""
if is_ours(cur):
    # previous install: recover the original status line that was wrapped (the argument after our script)
    try:
        parts = shlex.split(cur)
    except ValueError:
        parts = []
    if parts and "notchquota-statusline" in parts[0] and len(parts) > 1:
        orig = parts[1]                                 # oldest format: notchquota-statusline.sh 'original'
    elif len(parts) > 2 and parts[1] == "statusline":
        orig = parts[2]                                 # notchquota.py / notchpeek.py statusline 'original'
else:
    orig = cur
sl["type"] = "command"
sl["command"] = f"{script} statusline" + (" " + shlex.quote(orig) if orig else "")
s["statusLine"] = sl

with open(path, "w") as f:
    json.dump(s, f, indent=2, ensure_ascii=False)
print("Hooks installed:", ", ".join(e for e, _, _ in wanted))
print("Status line     :", "wrapping -> " + orig if orig else "NotchPeek only (no previous status line)")
PY

# Clean up leftovers from the old install (the settings.json entries were already replaced above).
rm -f "$HOME/.claude/notchquota.py" "$HOME/.claude/notchquota-hook.py" "$HOME/.claude/notchquota-statusline.sh"
rm -rf "$HOME/.claude/notchquota-events"

echo
echo "Done. Restart Claude Code (hooks and the status line are read when a session starts)."
echo "Check the result after sending one message:"
echo "  ls ~/.claude/notchpeek-events/        # toast and chip"
echo "  cat ~/.claude/notchpeek-usage.json    # quota"
