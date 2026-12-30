#!/usr/bin/python3
# NotchPeek: one script for everything Claude Code needs.
#
# Called by Claude Code with a single argument (the event type):
#   Hooks (JSON on stdin, no output, always exit code 0):
#     start     UserPromptSubmit : the session starts working
#     pretool   PreToolUse       : records the name of the tool in use (chip "Edit", "Bash", ...)
#     tool      PostToolUse      : if it was "waiting for approval", goes back to "working"
#     notify    Notification     : Claude needs approval (toast)
#     stop      Stop             : task finished (toast + "Done" chip)
#     end       SessionEnd       : the session closed (delete its file)
#   Status line (JSON on stdin, prints the status line text):
#     statusline [original-command] : saves the quota (5-hour / weekly), then passes through to the original status line
#
# Output:
#   ~/.claude/notchpeek-events/<session_id>.json   status of each session (toast and chip)
#   ~/.claude/notchpeek-usage.json                 Claude Code quota (rings and bar)
import sys, os, json, time, re, subprocess

def main():
    ev = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        d = json.loads(sys.stdin.buffer.read().decode("utf-8", "ignore"))
    except Exception:
        d = {}
    if not isinstance(d, dict):
        d = {}

    sid = re.sub(r"[^A-Za-z0-9_-]", "", str(d.get("session_id") or ""))[:64]
    if not sid:
        return
    folder = os.path.expanduser("~/.claude/notchpeek-events")
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, sid + ".json")

    if ev == "end":
        try:
            os.remove(path)
        except OSError:
            pass
        return

    try:
        with open(path) as f:
            cur = json.load(f)
        if not isinstance(cur, dict):
            cur = {}
    except Exception:
        cur = {}

    now = time.time()
    st = dict(cur)

    if ev == "pretool":
        # Runs on every tool call: write only when the tool name or status changes.
        tool = str(d.get("tool_name") or "")[:60]
        if cur.get("state") == "done":
            return
        if cur.get("state") == "working" and cur.get("tool") == tool:
            return
        st["state"] = "working"
        st["tool"] = tool
        if not isinstance(cur.get("started"), (int, float)):
            st["started"] = now
    elif ev == "tool":
        # PostToolUse runs on every tool call: write only when needed.
        if cur.get("state") != "waiting":
            return
        st["state"] = "working"
        st["message"] = ""
    elif ev == "start":
        st["state"] = "working"
        st["started"] = now
        st["message"] = ""
        st["tool"] = ""
        st["duration"] = 0
    elif ev == "notify":
        msg = str(d.get("message") or "")
        kind = d.get("notification_type")
        is_permission = (kind == "permission_prompt") or (kind is None and "permission" in msg.lower())
        if not is_permission:
            return  # e.g. "waiting for input" after idle: no need to show it
        st["state"] = "waiting"
        st["message"] = msg
    elif ev == "stop":
        started = cur.get("started")
        st["state"] = "done"
        st["tool"] = ""
        st["duration"] = max(0, now - started) if isinstance(started, (int, float)) else 0
        st["message"] = clean(d.get("last_assistant_message")) or last_assistant_text(d.get("transcript_path"))
    else:
        return

    cwd = d.get("cwd") or cur.get("cwd") or os.getcwd()
    st["session_id"] = sid
    st["cwd"] = cwd
    st["project"] = os.path.basename(str(cwd).rstrip("/")) or str(cwd)
    st["updated"] = now
    ti = term_info()
    if ti:
        st["term"] = ti

    tmp = os.path.join(folder, "." + sid + ".tmp")
    with open(tmp, "w") as f:
        json.dump(st, f, ensure_ascii=False)
    os.replace(tmp, path)


def term_info():
    e = os.environ
    t = {}
    if e.get("__CFBundleIdentifier"):
        t["bundle"] = e["__CFBundleIdentifier"]       # e.g. com.googlecode.iterm2, com.jetbrains.WebStorm
    sess = e.get("ITERM_SESSION_ID", "")
    if ":" in sess:
        t["iterm_session"] = sess.split(":", 1)[1]    # iTerm2 session GUID
    return t


def clean(text):
    if not isinstance(text, str):
        return ""
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"[`*_#>]+", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:220] + ("…" if len(text) > 220 else "")


def last_assistant_text(transcript):
    """Text of the last assistant message from the .jsonl transcript (only the end of the file is read)."""
    try:
        path = os.path.expanduser(str(transcript or ""))
        if not os.path.isfile(path):
            return ""
        size = os.path.getsize(path)
        with open(path, "rb") as f:
            f.seek(max(0, size - 400_000))
            lines = f.read().decode("utf-8", "ignore").splitlines()
        for line in reversed(lines):
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if obj.get("type") != "assistant":
                continue
            content = (obj.get("message") or {}).get("content")
            if isinstance(content, str):
                text = content
            else:
                text = " ".join(b.get("text", "") for b in (content or [])
                                if isinstance(b, dict) and b.get("type") == "text")
            text = clean(text)
            if text:
                return text
    except Exception:
        pass
    return ""


def newest_window(old, new):
    """Pick between the saved quota window and the one a session reports.

    Every Claude Code session writes the same file, and an idle one still holds the numbers from its
    last request. A later reset time wins; within one window usage only goes up.
    """
    if not (old and new):
        return new or old
    try:
        a = (float(old["resets_at"]), float(old["used_percentage"]))
        b = (float(new["resets_at"]), float(new["used_percentage"]))
    except (KeyError, TypeError, ValueError):
        return new
    return new if b >= a else old


def save_usage(d):
    """Save `rate_limits` from the status line JSON to ~/.claude/notchpeek-usage.json."""
    rl = d.get("rate_limits") if isinstance(d, dict) else None
    rl = rl or {}
    fh, sd = rl.get("five_hour"), rl.get("seven_day")
    if not (fh or sd):
        return
    p = os.path.expanduser("~/.claude/notchpeek-usage.json")
    try:
        with open(p) as f:
            old = json.load(f)
    except Exception:
        old = {}
    five = newest_window(old.get("five_hour"), fh)
    week = newest_window(old.get("seven_day"), sd)
    # A session that only has older numbers must not make the saved ones look fresh.
    if (fh and five != fh) or (sd and week != sd):
        return
    out = {"updated": time.time(), "five_hour": five, "seven_day": week}
    tmp = p + ".tmp"
    with open(tmp, "w") as f:
        json.dump(out, f)
    os.replace(tmp, p)


def statusline(orig):
    raw = sys.stdin.buffer.read()
    try:
        save_usage(json.loads(raw.decode("utf-8", "ignore")))
    except Exception:
        pass
    out = b""
    if orig:
        try:
            r = subprocess.run(orig, shell=True, executable="/bin/bash", input=raw,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
            out = r.stdout
        except Exception:
            pass
    else:
        out = b"NotchPeek\n"
    try:
        sys.stdout.buffer.write(out)
        sys.stdout.buffer.flush()
    except Exception:
        pass


if len(sys.argv) > 1 and sys.argv[1] == "statusline":
    try:
        statusline(sys.argv[2] if len(sys.argv) > 2 else "")
    except Exception:
        pass
else:
    try:
        main()
    except Exception:
        pass
sys.exit(0)
