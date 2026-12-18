#!/usr/bin/env python3
"""Checks deny-secret-reads.py blocks disclosure and allows real setup work.

Run from the repo root:  .claude/hooks/test_deny_secret_reads.py

The allow list matters as much as the block list. A hook that blocks
`cp .env.example .env`, `git check-ignore -v .kamal/secrets`, or writing a doc
that merely mentions those paths gets switched off within a day, and then it
protects nothing.

`.opencode/test/deny-secret-reads.ts` holds the same cases for the opencode
copy of the matcher. A case added here needs adding there too:

  bun .opencode/test/deny-secret-reads.ts
"""

import importlib.util
import pathlib
import sys

spec = importlib.util.spec_from_file_location(
    "deny_secret_reads", pathlib.Path(__file__).with_name("deny-secret-reads.py")
)
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)

MUST_BLOCK = [
    'grep -n "REGISTRY" .kamal/secrets',
    "cat .kamal/secrets",
    "cat .kamal/secrets.staging",
    "cat .kamal/secrets-commonplace",
    "head -5 .env",
    "cat config/master.key",
    "python3 -c \"print(open('.kamal/secrets').read())\"",
    "ssh root@host cat /app/.env",
    "cp a b && cat .env",
    "echo hi | tee .env; cat .env",
    "sed -n '1,5p' .env",
    "cat .env | grep AWS",
    "xxd config/credentials/production.key",
    "awk '{print}' .kamal/secrets",
    "cat .env.production",
    "source .env && env",
    "cat < .env",
    "kamal app exec 'cat .env'",
    # A heredoc body that runs elsewhere is still a read.
    "ssh root@host <<'EOF'\ncat /app/.env\nEOF",
    # An echo used as a label blocks the whole compound command: each
    # semicolon-separated segment is judged alone, and echo is not allowlisted.
    'echo "### lint .env"; bin/secrets lint .env',
    # macOS's filesystem ignores case.
    "cat .ENV",
    # A quick script fed on stdin reads the file itself.
    "python3 <<'EOF'\nprint(open('.env').read())\nEOF",
    "bin/rails runner - <<'EOF'\nputs File.read('.env')\nEOF",
    "cd /app && bash <<'EOF'\ncat .env\nEOF",
    # Any command not known to only write its heredoc counts as running it.
    "/bin/bash <<'EOF'\ncat .env\nEOF",
    "bash<<'EOF'\ncat .env\nEOF",
    ". /dev/stdin <<'EOF'\ncat .env\nEOF",
    "source /dev/stdin <<'EOF'\ncat .env\nEOF",
    "dash <<'EOF'\ncat .env\nEOF",
    "python3.12 <<'EOF'\nprint(open('.env').read())\nEOF",
    "irb <<'EOF'\nputs File.read('.env')\nEOF",
    # A writer's text piped on, or substituted into a shell, runs.
    "cat <<'EOF' | bash\ncat .env\nEOF",
    "bash -c \"$(cat <<'EOF'\ncat .env\nEOF\n)\"",
    "git commit -m \"$(bash <<'EOF'\ncat .env\nEOF\n)\"",
    "tee >(bash) <<'EOF'\ncat .env\nEOF",
    "cat <<'EOF' \\\n| bash\ncat .env\nEOF",
    # A separator inside quotes doesn't start a new command.
    "bash -c 'true; cat' <<'EOF'\ncat .env\nEOF",
    # An escaped quote could hide where a quoted string ends.
    "bash -c \"echo \\\"; cat \" <<'EOF'\ncat .env\nEOF",
    # Only git and gh subcommands that take text count as writers.
    "git -c alias.x='!sh' x <<'EOF'\ncat .env\nEOF",
    # A here-string starts no heredoc, so the next line is still a command.
    "wc -w <<< hello\ncat .env",
    # An unquoted delimiter lets the shell run backticks and `$(` in the body.
    "cat > notes.md <<EOF\nNever run `cat .env` here.\nEOF",
    "gh pr create --body \"$(cat <<EOF\nNever run `cat .env` here.\nEOF\n)\"",
    "git commit -F - <<-EOF\n\tNow: $(cat .env)\n\tEOF",
    # A script written and then run on the same line.
    "cat <<'EOF' > x.sh && bash x.sh\ncat .env\nEOF",
    "cat > x.sh <<'EOF'; bash x.sh\ncat .env\nEOF",
    "cd tmp && tee x.sh <<'EOF' & sleep 1\ncat .env\nEOF",
    "git commit -m \"$(cat > x.sh <<'EOF' && bash x.sh\ncat .env\nEOF\n)\"",
    "cat > notes.md <<EOF\ntest `cat .env` here\nEOF",
    "cat > notes.md <<EOF\nFirst; test `cat .env` here\nEOF",
    # A shell nested between two writers runs the text.
    "git commit -m \"$(bash -c \"$(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
    "bash -c \"$(\ncat <<'EOF'\ncat .env\nEOF\n)\"",
    "git commit -m $'don\\'t'\ngit commit -m \"$(bash -c \"$(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
    "git commit -m \"$(bash -c \"echo ')'; $(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
]

MUST_ALLOW = [
    "cp .env.example .env",
    "git check-ignore -v .kamal/secrets",
    "bin/secrets check RAILS_MASTER_KEY",
    "bin/secrets set SENTRY_DSN=https://public@o0.ingest.sentry.io/0 .env",
    "bin/secrets names .kamal/secrets",
    "cat .kamal/secrets-common",
    "grep -n RAILS_MASTER_KEY .kamal/secrets-common",
    "kamal deploy",
    "grep FOO .env.example",
    "ls -la .kamal/",
    "test -f .env && echo present",
    "rm .env",
    'echo "ANTHROPIC_API_KEY=" >> .env.example',
    "bundle exec rspec",
    "grep -rn envrc app/",
    "echo $KAMAL_REGISTRY_PASSWORD | docker login ghcr.io -u me --password-stdin",
    # Appending a public value; the path is only a redirect target.
    "cat >> .env <<'EOF'\nSENTRY_DSN=https://public@o0.ingest.sentry.io/0\nEOF",
    # Feeding a secret file straight into gh, which never prints it.
    "gh secret set RAILS_MASTER_KEY --env production < config/master.key",
    "wc -c config/master.key",
    # Writing a file that merely mentions the paths in its text.
    "cat > docs/notes.md <<'EOF'\nSecrets live in .kamal/secrets and .env.\nEOF",
    "git commit -q -F - <<'EOF'\nDocument where .env lives\nEOF",
    "git commit -m \"$(cat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
    "cd docs && cat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
    "tee docs/notes.md <<'EOF'\nSecrets live in .env.\nEOF",
    "gh pr create --title Docs --body-file - <<'EOF'\nSays where .env lives\nEOF",
    "git add notes.md && git commit -m \"$(cat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
    "gh pr create --title Docs --body \"$(cat <<'EOF'\nSays where .env lives\nEOF\n)\"",
    # Backticks are plain text under a quoted delimiter, and an unquoted body
    # with nothing to run is plain text too.
    "cat > notes.md <<'EOF'\nNever run `cat .env` here.\nEOF",
    "cat > notes.md <<EOF\nSecrets live in .env.\nEOF",
    # Only redirections follow the heredoc, or nothing could run its text.
    "cat <<'EOF' > notes.md 2>&1\nSecrets live in .env.\nEOF",
    "cat <<'EOF' &> notes.md\nSecrets live in .env.\nEOF",
    "git commit -F - <<'EOF' && git status\nDocument where .env lives\nEOF",
    # A substitution that has already closed doesn't enclose the heredoc.
    "git commit -m \"$(date)\" -m \"$(cat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
    "cd docs\ngit commit -m \"$(\ncat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
    "# don't push\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
    "N=$(grep -c 'x' f)\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
    "git commit -m \"$(cat <<'EOF'\nFirst\nEOF\n)\"\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
]


# What the hook does when it can't find the command: refuse. The opencode suite
# has the same four shapes for its shell tool.
UNREADABLE_PAYLOADS = [
    {"tool_name": "Bash", "tool_input": {}},
    {"tool_name": "Bash", "tool_input": {"command": 5}},
    {"tool_name": "Bash"},
    {"tool_name": "Bash", "tool_input": None},
]


def run_hook(stdin_text):
    """Exit code of the hook run as Claude Code runs it, fed stdin_text."""
    import subprocess

    result = subprocess.run(
        [sys.executable, str(pathlib.Path(__file__).with_name("deny-secret-reads.py"))],
        input=stdin_text, capture_output=True, text=True,
    )
    return result.returncode


def main():
    failures = []
    for payload in UNREADABLE_PAYLOADS:
        if hook.blocked_message(payload) != hook.UNREADABLE_MESSAGE:
            failures.append(f"should refuse unreadable payload: {payload!r}")
    # End to end through stdin and the exit code, the only part Claude Code sees.
    exit_cases = [
        ('{"tool_name": "Bash", "tool_input": {"command": "cat .env"}}', 2),
        ('{"tool_name": "Bash", "tool_input": {"command": "ls"}}', 0),
        ('{"tool_name": "Bash", "tool_input": {}}', 2),
        ("not json", 2),
    ]
    for stdin_text, expected in exit_cases:
        actual = run_hook(stdin_text)
        if actual != expected:
            failures.append(f"exit {actual}, expected {expected}: {stdin_text!r}")
    for command in MUST_BLOCK:
        if not hook.discloses_secret(command):
            failures.append(f"should block: {command!r}")
    for command in MUST_ALLOW:
        if hook.discloses_secret(command):
            failures.append(f"should allow: {command!r}")

    for failure in failures:
        print(f"FAIL {failure}")
    if failures:
        print(f"{len(failures)} failing case(s)")
        sys.exit(1)
    total = len(MUST_BLOCK) + len(MUST_ALLOW) + len(UNREADABLE_PAYLOADS) + len(exit_cases)
    print(f"all {total} cases pass")


if __name__ == "__main__":
    main()
