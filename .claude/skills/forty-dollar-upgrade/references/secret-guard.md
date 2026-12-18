# The secret guard and `.opencode/`: always take them, in both copies

Read when the range touches `.claude/hooks/`, `.opencode/`, or either test
suite.

**`.opencode/` is not on this list — take it.** It is easy to mistake for
template-only, because a project that never opens opencode sees no effect from
it. Take it anyway. `.opencode/plugins/deny-secret-reads.ts` is the second copy
of the command guard that keeps secret values out of the transcript, and its
whole point is that the protection does not depend on which editor someone
opens the repo in. A fork carrying only `.claude/hooks/deny-secret-reads.py`
has no guard at all the first time anyone tries opencode, and nothing announces
that. The same goes for `.opencode/opencode.json`'s `permission` block, which
is the counterpart to `.claude/settings.json`'s Read denials.

Two rules when a change lands in either copy:

- **Apply it to both.** They are hand-ported and share no source, so an
  upstream hunk touching the path pattern, the safe-verb list, the segment
  splitting, or the heredoc handling has a counterpart in the other language.
  Applying one and not the other leaves the repo protected in one editor and
  open in the other.
- **Run both suites afterwards**, and check the counts line up. The opencode
  suite also runs its grep-tool cases (`GREP_MUST_BLOCK` and
  `GREP_MUST_ALLOW`), which have no Claude Code copy, so its total should be
  the Claude Code total plus those:

  ```bash
  .claude/hooks/test_deny_secret_reads.py    # Claude Code
  bun .opencode/test/deny-secret-reads.ts    # opencode
  ```

  Any other gap means a case landed in one suite only. Adapt
  `.opencode/opencode.json` the way you would any config file — a fork may add
  its own `references` or `mcp` block, and its `lsp` command has to match how
  this project runs `ruby-lsp` — but leave the `permission` denials alone
  unless the set of secret paths itself changed, and never widen
  `*.kamal/secrets` / `*.kamal/secrets.*` into a single `*.kamal/secrets*`,
  which would block the committed `secrets-common` and break ordinary setup
  work.
