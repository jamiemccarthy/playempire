# Claude Code sessions: what they load, and what they get wrong

## Keep what a session loads small

CLAUDE.md is loaded in every session. A skill's `SKILL.md` is loaded when the
skill is used, and again after each compaction. A file under `references/` costs
something only when it is read. So:

- **Keep a rule in CLAUDE.md if breaking it does harm before anyone would think to
  look it up.** Explanations, history, and how to change something belong in a
  skill.
- **Aim for a `SKILL.md` under about 16 KB** (roughly 4,000 tokens). Open it with
  a table of "when you're doing this, read that reference", and keep in it only
  the overview and the mistakes that give no warning.
- **Split the skills that are loaded often, not the ones that are large.** A large
  skill nobody loads costs nothing. Counting `Skill` calls (below) shows which
  ones are loaded.
- **Move text word for word, then look for every old line in the new files** and
  account for each one that is missing. Facts get lost when text is reworded on
  the way. Then search the repo, code comments included, for anything that names
  a section you moved.
- **Start a new session after editing a skill.** A session that already loaded it
  keeps the old copy, even after a compaction.

Two habits help as well: `/clear` between unrelated tasks, and one precise search
in a documentation MCP server rather than several, because each returns whole
pages. Four searches of Cloudflare's docs cost one session about 32,000 tokens
(2026-12-09).

## Mark what a skill says about the code

Skill text that describes code goes wrong silently: the code changes, or an
upgrade copies in a passage about a fix the project never made, and nothing
fails. `bin/check-skills` runs in CI and catches some of it if the text is
marked:

- **A claim** after a passage that says what the code does:
  `<!-- forty-dollar-claim: config/**/*.rb has "log_arguments = false" when app/mailers/user_mailer.rb exists -->`.
  A false claim fails CI.
- **A listing**, a code block copying a file, starts with a comment naming the
  file (`# app/jobs/purge_job.rb`), so the check can compare the two.
- **Text about one setup option** goes under a heading that starts with its
  name ("On Brevo: ..."), so a project can remove the sections it didn't take.
- **A `§ "Heading"` pointer** names its file in the same sentence unless the
  heading is in the current one; the check resolves every pointer.

`docs/upgrading/README.md` § "Marking skill text so tools can check it" has the
full rules and the condition language. A change a project built earlier has to
act on also gets an upgrade note there, in the same commit.

## Limit MCP servers to the tools the project uses

The names of a server's tools are listed in every session, even when the tools
themselves load on demand.

- **Better Stack** lists 768 tools. The address
  `https://mcp.betterstack.com?toolsets=telemetry,monitoring,on-call` leaves about
  199: logs, uptime checks and incidents. Leave out its `errors` group if the
  project uses Sentry. Changing the address means signing in again. Figures read
  2026-12-09; the groups are listed at
  https://betterstack.com/docs/getting-started/integrations/mcp/tools/ under "Load
  fewer tools".
- **Servers set up for your whole account, and claude.ai connectors,** appear in
  every project. To turn one off in this project only, run `/mcp`, pick it, and
  choose Disable (Claude Code docs, 2026-12-09).

## Find what to document by counting failures

Claude Code keeps each session in `~/.claude/projects/<project>/*.jsonl`. Counting
the failed tool calls by tool and error message shows what keeps going wrong. On
one site, two weeks of sessions held at least 18 failed production queries out of
204, all from a wrong argument, table or column name. No single session would
have noticed. A 65-line reference now covers them.

- Count each tool call once, by its id. A transcript can repeat them.
- Print counts and short extracts only. Transcripts hold whatever was on screen.
- Count the `Skill` calls at the same time, to see which skills are used.
