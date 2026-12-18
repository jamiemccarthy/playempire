# The guard that keeps secrets out of the transcript

How the guard works, and how to change it. CLAUDE.md § Secrets has the rules for
everyday use.

**A command guard, in two copies — one per editor.** Both refuse any Bash command that names `.env`, `.kamal/secrets`, `config/master.key`, or `config/credentials/*.key` in a way that could print it. They match the command's text, so they catch accidents, not someone set on getting past them: `cat .e""nv`, a shell glob like `cat .e*`, or copying the file and reading the copy all go through.

| Editor | Guard | Path denials | Test suite |
|---|---|---|---|
| Claude Code | `.claude/hooks/deny-secret-reads.py` (a `PreToolUse` hook) | `.claude/settings.json` denies the Read tool on those paths | `.claude/hooks/test_deny_secret_reads.py` |
| opencode | `.opencode/plugins/deny-secret-reads.ts` (a plugin hooked before each tool runs; it exports both the opencode 1.x and 2.x plugin shapes) | `.opencode/opencode.json` denies read and edit on the same paths; the plugin also blocks a grep tool call aimed at them | `bun .opencode/test/deny-secret-reads.ts` |

**Keep the two in sync.** They are hand-ported to each other and share no source, so a change to the path pattern, the safe-verb list, the segment splitting, or the heredoc handling has to land in both, with the matching case added to both suites. Let them drift and the guard's behavior depends on which editor is open, with nothing announcing the difference. Run both suites after editing either — the allow cases matter as much as the block cases, since a guard that blocks ordinary setup work gets switched off and then protects nothing.

Three behaviors worth knowing, all shared by the copies. A shell call whose command the guard can't read (missing, not a string, or input that isn't JSON) is refused, not allowed: if an editor update changes what it hands the guard, everything stops working that day, instead of the guard silently passing everything. Each `;`-separated segment is judged on its own, so an `echo` label that spells one of those paths blocks the whole line even when the command it labels is allowed — run `bin/secrets` without a label in front. And the committed `.kamal/secrets-common` is exempt, because every line in it is `NAME=$NAME` and it holds nothing to disclose. In `opencode.json` that exemption is what the two narrow globs `*.kamal/secrets` and `*.kamal/secrets.*` are for; a single `*.kamal/secrets*` would block the committed file and break ordinary setup work.

One check exists only in the opencode copy. opencode's `grep` permission matches the search regex rather than a path, and a grep with an `include` glob searches gitignored files too (even `include: "*"` reaches `.env`), so the plugin rejects a grep whose `path` or `include` reaches a secret file (checked against opencode 1.18.32 and its ripgrep flags on 2026-10-04). Claude Code needs no equivalent, because it applies the Read denials in `.claude/settings.json` to its own Grep tool.

An opencode plugin that fails to load produces only a `WARN` line in opencode's log, and the guard is then simply absent. After changing the plugin or upgrading opencode, load it and read what opencode says:

```bash
opencode debug agents --standalone --print-logs --log-level info 2>&1 >/dev/null | grep -i plugin
```

A `loading plugin` line naming `deny-secret-reads.ts` with no `failed to load plugin` after it means it loaded. Checked on opencode 2.4.5, 2026-12-18. On 2.2.5 (2026-11-23) `opencode reload` loads nothing unless an opencode server is already running, so it is not a check on its own.

## Changing what it blocks

1. **Add the case to both suites first, and check that it fails on the current
   guard.** A case that already passes proves nothing about the change.
2. **Add a case for ordinary work that looks similar**, to the list of commands
   that must be allowed.
3. **Keep the checks that were there.** A new rule that replaces an old one can let
   through what the old one caught. Require both.

## Known gaps, left open on purpose

The guard is there to catch accidents. An automated review of a change to it will
tend to report these again. Closing them would block ordinary work, or would need
much more shell parsing, written twice:

- A script written to a file by a heredoc and run on a later line. Writing notes
  that mention a protected path and then running `git add` has the same shape.
- A nested shell whose `$(` opens on an earlier line, when quoting the guard
  doesn't follow, such as `$'...'` with an escaped quote, comes before it.
