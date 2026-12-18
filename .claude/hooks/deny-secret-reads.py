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

# Commands that take a heredoc body as text to write or send, never as commands
# to run. Every other heredoc body is read as part of the command: bash, ssh,
# python3.12, `. /dev/stdin` and many more run their body, and no list of
# interpreters is ever complete, so the list kept here is of writers instead.
HEREDOC_WRITERS = (
    "cat", "tee", "git commit", "git tag", "gh pr", "gh issue", "gh release",
)

# The writers that can put the body in a file, which a later command can run.
FILE_WRITERS = ("cat", "tee")

# A command following the heredoc on its own line: `&&`, `;` or `&`, but not the
# `&` in a redirection such as `2>&1` or `&>log`.
NEXT_COMMAND = re.compile(r";|(?<![<>])&(?!>)")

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


def starts_with_writer(text):
    text = text.strip().lstrip("(")
    return any(text == w or text.startswith(w + " ") for w in HEREDOC_WRITERS)


def last_unquoted_segment(text):
    """What follows the last `;`, `|` or `&` that is outside quotes."""
    quote, start = None, 0
    for index, char in enumerate(text):
        if quote:
            if char == quote:
                quote = None
        elif char in "'\"":
            quote = char
        elif char in ";|&":
            start = index + 1
    return text[start:]


def enclosing_commands(before):
    """The command at each level of `$(` still open at the end of `before`.

    For `git commit -m "$(bash -c "$(cat`, the three start with `git commit`,
    `bash -c` and `cat`. `before` can span several lines. Quotes are tracked
    separately inside each `$(`, as the shell does.
    """
    levels = [{"start": 0, "quote": None, "command": True}]
    index = 0
    while index < len(before):
        char, level = before[index], levels[-1]
        if level["quote"] == "'":
            if char == "'":
                level["quote"] = None
        elif char == "\\":
            index += 1
        elif before.startswith("$(", index):
            index += 1
            levels.append({"start": index + 1, "quote": None, "command": True})
        elif level["quote"]:
            if char == '"':
                level["quote"] = None
        elif char in "'\"":
            level["quote"] = char
        elif char == "(":
            levels.append({"start": index + 1, "quote": None, "command": False})
        elif char == ")":
            if len(levels) > 1:
                levels.pop()
        elif char == "#" and (index == 0 or before[index - 1].isspace()):
            while index + 1 < len(before) and before[index + 1] != "\n":
                index += 1
        elif char in ";|&\n":
            level["start"] = index + 1
        index += 1
    return [before[level["start"]:] for level in levels if level["command"]]


def heredoc_feeds_writer(line, match, earlier=""):
    """Whether the heredoc `match` found on `line` is text for a writer.

    The command that takes the heredoc is the innermost before the `<<`: `cat`
    in `git commit -m "$(cat <<EOF`. The one that receives the result is the
    start of the shell segment: `git commit` there, `cat` in
    `cd app && cat > notes.md <<EOF`, and `bash` in `bash -c "$(cat <<EOF`.
    Both have to be writers, and so does every command nested between them,
    including one whose `$(` was opened in `earlier`, the lines before this one.

    The body is read whenever the text could go on to something that runs it,
    or the line hides where it goes: a pipe after the `<<` (`cat <<EOF | bash`),
    process substitution (`tee >(bash) <<EOF`), or a line continued with `\\`.
    A backslash or backtick before the `<<` is read the same way, because the
    quote tracking here doesn't model escapes or backtick substitution. So is a
    body that `cat` or `tee` writes when another command follows on the line,
    as in `cat <<EOF > x.sh && bash x.sh`.
    """
    before, after = line[: match.start()], line[match.end():]
    if "|" in after or ">(" in line or "<(" in line or line.rstrip().endswith("\\"):
        return False
    if "\\" in before or "`" in before:
        return False
    inner = re.split(r"[;|&`]|\$\(", before)[-1]
    receiver = last_unquoted_segment(before)
    # The line is also checked alone, so a quote misread in `earlier` can't hide
    # a command on it.
    commands = [inner, receiver, *enclosing_commands(before), *enclosing_commands(earlier + before)]
    writes_file = any(first_words(part.strip().lstrip("("), 1) in FILE_WRITERS for part in commands)
    if writes_file and NEXT_COMMAND.search(after):
        return False
    return all(starts_with_writer(part) for part in commands)


# With an unquoted delimiter (`<<EOF`), the shell runs these inside the body.
SUBSTITUTION = re.compile(r"`|\$\(")


def strip_heredoc_bodies(command):
    """Drop the heredoc bodies that are text being written, not commands.

    Only a body fed to one of HEREDOC_WRITERS is dropped, and only if the shell
    runs nothing inside it. Any other body is kept and judged line by line like
    the rest of the command, because it may run and print a file.
    """
    lines = command.split("\n")
    kept, commands, index = [], [], 0
    while index < len(lines):
        line = lines[index]
        kept.append(line)
        earlier = "".join(previous + "\n" for previous in commands)
        commands.append(line)
        index += 1
        match = HEREDOC_START.search(line)
        if not match or not heredoc_feeds_writer(line, match, earlier):
            continue
        quote, delimiter = match.groups()
        end = index
        while end < len(lines) and lines[end].strip() != delimiter:
            end += 1
        body = lines[index:end]
        if not quote and SUBSTITUTION.search("\n".join(body)):
            # Marked as text and kept in one segment, so wording such as
            # "test" or "cp" isn't taken for a command in SAFE_VERBS.
            kept.extend("heredoc text: " + re.sub(r"[;|&]", " ", line) for line in body)
        index = end + 1  # skip the closing delimiter line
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
