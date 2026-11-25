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
    # Pins the -common boundary: only that exact name is exempt.
    "cat .kamal/secrets.staging",
    "cat .kamal/secrets-commonplace",
    # macOS's filesystem ignores case.
    "cat .ENV",
    # A quick script fed on stdin reads the file itself.
    "python3 <<'EOF'\nprint(open('.env').read())\nEOF",
    "bin/rails runner - <<'EOF'\nputs File.read('.env')\nEOF",
    "cd /app && bash <<'EOF'\ncat .env\nEOF",
    # A here-string starts no heredoc, so the next line is still a command.
    "wc -w <<< hello\ncat .env",
]

MUST_ALLOW = [
    "cp .env.example .env",
    "git check-ignore -v .kamal/secrets",
    "bin/secrets check RAILS_MASTER_KEY",
    "bin/secrets set SENTRY_DSN=https://public@o0.ingest.sentry.io/0 .env",
    "bin/secrets names .kamal/secrets",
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
    # Committed, holds only NAME=$NAME indirections, so reading it is fine.
    "cat .kamal/secrets-common",
    "grep -n RAILS_MASTER_KEY .kamal/secrets-common",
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
