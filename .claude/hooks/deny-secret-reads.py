#!/usr/bin/env python3
"""PreToolUse(Bash) hook: refuse commands that would print a secrets file.

A secret printed to a terminal is in the session transcript permanently, and
the only remedy afterwards is rotating the secret. This checks the command
text, so it covers every utility that could do the printing -- cat, grep,
head, awk, sed, xxd, python -c, a redirect -- rather than a list of tools.

Exit 2 blocks the call and hands stderr back to Claude as the reason.

Known false positive: naming one of these paths in a command that could not
print it -- searching *for* the string, as in `grep -rn "cat .env" docs/`, or
labelling output with `echo "### lint .env"; bin/secrets lint .env`. Each
semicolon-separated segment is judged on its own, so the echo blocks the whole
line even though the command it labels is allowlisted. Write the path so it
isn't spelled -- `grep -rn "cat [.]env"` -- or drop it from the label, rather
than loosening the rule.

This is one of two copies of the same matcher, one per editor:

  .claude/hooks/deny-secret-reads.py        Claude Code (this file)
  .opencode/plugins/deny-secret-reads.ts    opencode

They are hand-ported to each other and share no source, so a change to either
has to be made in both, along with the matching case in both test suites. Let
them drift and the guard's behavior depends on which editor is open, with
nothing announcing the difference.

After editing, run both:

  .claude/hooks/test_deny_secret_reads.py
  bun .opencode/test/deny-secret-reads.ts
"""

import json
import re
import sys

# Files whose contents must never reach the transcript. Matched ignoring case,
# because macOS's default filesystem does: `cat .ENV` reads `.env`.
SECRET_PATH = re.compile(
    r"(?:^|[^A-Za-z0-9_.\-])"
    r"(?:"
    # `.kamal/secrets-common` is deliberately excluded: it is committed and
    # holds only NAME=$NAME indirections, so reading it discloses nothing.
    r"\.kamal/secrets(?!-common(?![A-Za-z0-9_.\-]))[^\s]*"
    r"|\.env(?:\.[A-Za-z0-9_\-]+)?(?![A-Za-z0-9_.\-])"
    r"|config/master\.key"
    r"|config/credentials/[^\s]*\.key"
    r")",
    re.IGNORECASE,
)

# Mentions that cannot disclose anything.
EXAMPLE_FILE = re.compile(r"\.env\.(?:example|sample)", re.IGNORECASE)
REDIRECT_TARGET = re.compile(r">>?\s*[^\s;|&<>]+")

# Verbs that name the file without revealing its contents.
SAFE_VERBS = (
    "cp", "mv", "rm", "touch", "chmod", "chown", "ls", "stat", "test", "mkdir",
    "git check-ignore", "git ls-files", "git status", "git check-attr",
    "gh secret", "wc",
    "bin/secrets", "./bin/secrets",
)

# Verbs that run a heredoc body as commands, so its body still has to be read.
# Any word on the heredoc's line counts, so `cd app && bash <<EOF` and
# `cat <<EOF | bash` are caught too.
EXECUTING_VERBS = (
    "ssh", "sh", "bash", "zsh", "eval", "xargs", "docker", "podman",
    "kamal", "kubectl",
    "python", "python3", "ruby", "node", "perl", "bin/rails",
)

# `<<<` is a here-string, not a heredoc, so it starts no body to skip.
HEREDOC_START = re.compile(r"(?<!<)<<(?!<)-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")

MESSAGE = """Blocked: that command names a file holding live secret values.

Printing one puts it in the transcript permanently, and the only remedy
afterwards is rotating the secret. To get what you need:

  bin/secrets names [FILE]           # which names are set
  bin/secrets check NAME [FILE]      # set / empty / length, never the value
  bin/secrets set NAME=VALUE [FILE]  # write a PUBLIC value (DSN, bucket, ID)

FILE defaults to .env; pass .kamal/secrets for the Kamal file.
If a value must actually be used, pass it as "$NAME" without echoing it.
Real secrets are the user's to paste into the file -- ask, don't fetch.
"""

UNREADABLE_MESSAGE = """Blocked: the secret guard could not read this shell call's command.

The hook (.claude/hooks/deny-secret-reads.py) expects the command as a string
at tool_input.command. If Claude Code has changed what it sends, update the
hook and its tests rather than removing it.
"""


def first_words(text, count=2):
    return " ".join(text.split()[:count])


def strip_heredoc_bodies(command):
    """Drop heredoc bodies -- they are content being written, not read.

    A body introduced by ssh/bash/etc. is kept, because there the body is a
    command list that runs somewhere else and can print a file.
    """
    lines = command.split("\n")
    kept, index = [], 0
    while index < len(lines):
        line = lines[index]
        kept.append(line)
        index += 1
        match = HEREDOC_START.search(line)
        if not match:
            continue
        if any(token.lstrip("(") in EXECUTING_VERBS for token in line.split()):
            continue
        delimiter = match.group(2)
        while index < len(lines) and lines[index].strip() != delimiter:
            index += 1
        index += 1  # skip the closing delimiter line
    return "\n".join(kept)


def discloses_secret(command):
    for segment in re.split(r"[;|&\n]", strip_heredoc_bodies(command)):
        scannable = REDIRECT_TARGET.sub("", EXAMPLE_FILE.sub("", segment))
        if not SECRET_PATH.search(scannable):
            continue
        verb = first_words(segment)
        if any(verb == safe or verb.startswith(safe + " ") for safe in SAFE_VERBS):
            continue
        return True
    return False


def blocked_message(payload):
    """The reason to refuse this call, or None to let it run.

    A call whose command can't be found is refused rather than allowed: if
    Claude Code ever changes the shape of what it sends, a guard that quietly
    allows everything protects nothing, while one that refuses everything gets
    noticed the same day.
    """
    tool_input = payload.get("tool_input") if isinstance(payload, dict) else None
    command = tool_input.get("command") if isinstance(tool_input, dict) else None
    if not isinstance(command, str):
        return UNREADABLE_MESSAGE
    if discloses_secret(command):
        return MESSAGE
    return None


def main():
    # Any other exit code lets the call run, so a crash here must not escape.
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        payload = None
    message = blocked_message(payload)
    if message is not None:
        sys.stderr.write(message)
        sys.exit(2)


if __name__ == "__main__":
    main()
