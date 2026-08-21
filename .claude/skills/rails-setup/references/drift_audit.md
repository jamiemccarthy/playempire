# Drift audit

rails-base is a maximalist template. When the user opts out of a service at
D2.1, picks Brevo at D2.2, or makes any other deviation from the default
stack, the rest of the skill walks them through configuring what they're
keeping — but it doesn't always remove what they're not. Leftovers leak
through anywhere the skill's prose doesn't explicitly target.

This audit catches the leakage. Run it at the **end of every phase** and as
the **first action when resuming** a phase (after reading the scratchpad,
before doing any new work). It's a mechanical, fast grep against the
user's recorded decisions.

## Token map

Each row: a decision the user may have recorded → tokens that should NO
LONGER appear in real project code if the user opted out / branched away.

| Trigger | Tokens to grep for |
|---|---|
| D2.1 = Skip Sentry | `Sentry`, `sentry-rails`, `SENTRY_DSN` |
| D2.1 = Skip BetterStack | `betterstack`, `BETTERSTACK_`, `OTEL_`, `opentelemetry` |
| D2.1 = Skip transactional email | `resend`, `Resend`, `RESEND_`, `Brevo`, `BREVO_`, `letter_opener` |
| D2.1 = Skip R2 | `cloudflare:` (in storage.yml), `R2`, `r2.cloudflarestorage`, `pub-.*\.r2\.dev`, `AWS_BUCKET`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` |
| D2.2 = Resend (not Brevo) | `Brevo`, `BREVO_`, `smtp-relay.brevo.com` |
| D2.2 = Brevo (not Resend) | `gem "resend"`, `Resend.api_key`, `RESEND_API_KEY`, `:resend` (delivery_method) |
| D1.5 = sqlite | `pgvector`, `postgresql`, `pg18`, `CREATE EXTENSION vector` |
| D1.5 = non-pgvector Postgres | `pgvector` |
| No AI features (the default — no client gem ships in the Gemfile, so this only finds leftovers if the project opted in and then backed out) | `ruby_llm`, `anthropic`, `openai`, `langchain`, `tiktoken`, `neighbor`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `CLOUDFLARE_GATEWAY_ID`, `CF_AIG_` |
| D0.5 = API-only | `dartsass`, `application.scss`, `app/assets/builds`, `letter_opener` (no dev mailer UI), `Hotwire`, `turbo-rails`, `stimulus` |
| D6.1 not chosen / styleguide skipped | (no audit — bare scss is fine) |

If the project added its own deviations (a different image processor, a
non-default Postgres major, etc.), extend the table in the scratchpad's
Notes section and grep for those too.

## Always exclude these paths

- `.claude/` — skill docs and scratchpad reference materials, full of
  these tokens by design
- `docs/PROJECT_ADR.md` and any `docs/*-history.md` — decision records
  describing what was considered/rejected
- `README.md`, `README*` — until Phase 6 rewrites them
- `Gemfile.lock` — read-only artifact; if a gem is wrong it's wrong in
  `Gemfile` and the lockfile will follow. **But:** after editing
  `Gemfile`, run `bundle install` before committing — CI fails with
  `Bundler::FrozenError` if `Gemfile.lock` falls out of sync.

## Always ignore these specific hits (universal false positives)

These hits surface on every audit but are never drift. Pre-exclude
them so they don't drown signal:

- `.vscode/extensions.json:anthropic.claude-code` — Anthropic's Claude
  Code VS Code extension recommendation, not an AI feature of the app.
- Any line in the Skill rewrite TODO (scratchpad) that mentions
  `Brevo`, `Resend`, `Sentry`, `pgvector` etc. — the TODO discusses
  the project's deviations on purpose.
- Comments of the form `# (not Resend / not pgvector / ...)` — the
  project intentionally documenting what it rejected. Keep.

## Secret-handling guards are still in place

Separate from token drift, and quick. These four ship in rails-base and
protect every later phase; a fork can lose them to a stray edit or a
`.gitignore` change, and nothing else will notice:

```bash
ls .claude/hooks/deny-secret-reads.py .claude/settings.json bin/secrets
.claude/hooks/test_deny_secret_reads.py
git check-ignore -v .env .kamal/secrets config/master.key
```

The test script must print "all N cases pass", and all three paths must
report as ignored. If `.claude/settings.json` is missing its
`PreToolUse` hook entry or its `permissions.deny` block, restore both
from rails-base — see CLAUDE.md § Secrets.

## Solid Queue / Cache route to primary (Phase 3 onward)

Skip this until Phase 3 step 11 has run. After that, one command settles
whether the three coordinated single-DB edits are still all in place:

```bash
SECRET_KEY_BASE_DUMMY=1 DATABASE_URL=postgresql://dummy RAILS_ENV=production \
  bin/rails runner 'p Rails.application.config.solid_queue.connects_to'
```

Both `writing:` and `reading:` must be `:primary`. Anything naming `:queue`
means an environment file is overriding `application.rb` — most often the
line `solid_queue:install` writes into `config/environments/production.rb`.

Worth the second it costs: development and test never load `production.rb`,
so `bin/dev`, the spec suite, and `db:migrate` all pass with this broken.
It surfaces in the Docker `assets:precompile` step, after the multi-minute
bundle install.

## Project-specific accepted drift

After the first audit, the scratchpad Notes section grows a
"Accepted drift" subsection of the form:

```
file:token — one-line reason
```

Subsequent audits read this list FIRST and exclude matching hits
before grepping. Without this record, every audit re-surfaces the
same dismissed false positives and friction grows linearly with
sessions. **Recording is mandatory after accepting a hit — not
optional polish.**

## Recipe

For each applicable trigger, build a `git grep` excluding the always-skip
paths:

```bash
git grep -nE "PATTERN" \
  -- \
  ':!.claude/' \
  ':!docs/PROJECT_ADR.md' \
  ':!docs/*-history.md' \
  ':!README*' \
  ':!rails-setup-updates.md' \
  ':!Gemfile.lock'
```

Collect hits per file, then triage each:

**Trivial — fix silently, mention in summary.** Cases where the right
action is unambiguous given the trigger: unused gem references, dead
initializers, opted-out service env vars in `ci.yml`, placeholder
strings like `my_new_project_1`. Don't ask per-file; bulk-fix and
report `N files cleaned` at the end.

**Judgmental — `AskUserQuestion` per file.** Cases where the hit might
be intentional: a service name in a comment explaining what was
rejected and why, a token in prose that's about to be rewritten in
Phase 6, a third-party API reference that's deliberately kept for
optional future use. Options: "Fix", "Accept as intentional", "Defer
to next resume".

For Accept: record under scratchpad Notes per the "Project-specific
accepted drift" rule above. The next audit will pre-exclude it.

For Defer: leave a note in scratchpad and continue.

## When to run

- **End of every phase**, before marking the phase complete in the
  scratchpad. Optimize for shipping: bulk-fix Trivial hits, surface
  only Judgmental ones, then move on.
- **First action on every session resume**, before reading new
  instructions. Optimize for loading context: surface ALL hits,
  classify each carefully — drift accumulated silently between
  sessions and the audit is the cheapest way to catch it.
- **Once more during Phase 6**, after the TARGET-section rewrite in
  CLAUDE.md / README.md. The rewrite is freshly authored prose; it's
  easy for it to re-introduce a removed token (e.g. leaving
  `pgvector` in a rewritten "## Stack" section because the original
  TARGET had it). Audit after rewrite to catch the regression while
  it's cheap to fix.

The audit is fast enough (seconds) that running it more often than
strictly necessary costs nothing.
