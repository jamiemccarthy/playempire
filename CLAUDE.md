# CLAUDE.md

## Quick Commands

```bash
bin/dev                                              # Start dev server (Puma + dartsass:watch)
bundle exec rake rspec:claude                        # Run all specs (use this, not bare rspec — logs output, captures seed, skips coverage)
bundle exec rake rspec:claude ARGS="spec/path.rb"    # Run one file
bundle exec rake rspec:claude ARGS="--seed 1234"     # Replay a specific seed
bin/rubocop                                          # Lint
bin/rubocop -a                                       # Lint with autocorrect
bin/brakeman                                         # Security scan
```

For the full testing workflow (ordering-dependent failure methodology, factories, RSpec gotchas), load the `rails-testing` skill. For Turbo/Capybara/system-spec patterns, also load `rails-turbo`.

## Rails-Base Foundation Repo

If this repo's directory is named `rails-base`, it is a template/foundation repo for bootstrapping new projects. Work here should stay generic and unopinionated — do not add app-specific models, business logic, or domain code.

### Real projects: initial rails-setup

On the other hand, any of the following indicate that the template has been forked into a real project. Check any/all of these immediately upon startup:

- `pwd` does not end in `rails-base`
- `git config get remote.origin.url` does not end in `rails-base.git`
- `git log --oneline | wc -l` is less than 10

If this is a real project and no `## /rails-setup scratchpad` section exists below, the repo has not been set up yet. On any opening message that looks like a start signal, like "go", immediately invoke the `rails-setup` skill without asking for confirmation. The skill will take over with explicit pause-and-ask decision points inside the skill. You do not need to gate entry into the skill itself.

### Real projects: work ongoing

Once the user begins setup, the skill appends a `## /rails-setup scratchpad — DELETE AFTER LAUNCH` section to this file; that scratchpad's `Status:` line becomes the resumability anchor for every subsequent session until launch. Once production is live, the user deletes the scratchpad and this "Rails-Base Foundation Repo" block, and folds the durable decisions (Ruby manager, Postgres version, services in use, etc.) into a permanent `## Project environment` section.

## Capturing learnings: prefer skills, recognize upstream-worthy knowledge

When you discover a gotcha, fix, or non-obvious pattern worth remembering, the first instinct is **update a skill file**, not write a memory. Skills live in git, persist across sessions, and travel with the project. Memories are personal to one Claude install.

Then ask: is this knowledge project-specific, or would any Rails 8 project forked from `rails-base` benefit?

- **Project-specific** (this app's domain models, business logic, one-off ops choices) → update the relevant skill in this repo and commit.
- **Generic / stack-level** (Rails 8 behavior, gem interactions, Postgres, Kamal, Cloudflare, the testing harness, anything in the default rails-base stack) → the skill update belongs upstream in `rails-base`, not here. Do NOT edit `rails-base` directly — the user controls when and how upstream changes land. Instead, write a notes file to `working/rails-base-<topic>.md` describing exactly which skill file to change, what to add or remove, and why. Mention the file's existence to the user at the next pause point so they can hand it to a `rails-base` Claude session.

`working/` is gitignored. The notes file is a handoff, not a permanent artifact — be specific enough that the upstream Claude can act on it without re-doing the diagnosis.

If this repo IS `rails-base` (see "Rails-Base Foundation Repo" above), "upstream" is here — just update the skill directly.

## Philosophy

Boring stack. YAGNI. Mostly use Rails defaults. Minimize dependencies including gems. Server-side rendering with Hotwire over SPA complexity. Postgres for everything at launch — one datastore to run, back up, and pay for — with Redis or anything else added only when a specific limit is hit, not preemptively. Normalize first, denormalize only when profiling proves it necessary. Build a hobby-sized project quickly on free/cheap-tier services first, and assume we can scale it later if it gets popular.

## Language

Applies to what Claude writes to the user **and** to durable text in the repo — skills, docs, code comments. The reader was **not** in the work and does not share the vocabulary built up doing it. This is a hard default:

- Meaning before name. Say what a thing does in plain words first; the technical term, metric, or filename goes in parentheses if at all. "A spec that drives a real browser, so the JavaScript actually runs (`spec/system/`)" — **NOT** "the Cuprite suite".
- Plainify text. A term made up or coined while working on a task ("golden," "straggler sweep," "rigor gate," "loopback verification," "the Phase 3 spike") gets rephrased as plain English. Explain things to the user as if they have little knowledge of the docs and skills. Industry jargon — Rails, Postgres, HTTP terminology — is acceptable; jargon invented for Claude task management and skills is not. When you see made-up jargon in skills or plans, plainify it. The target is not only invented words — a real English word that is rare, archaic, or used metaphorically costs the reader the same stop-and-decode ("gloss" for *define*, "slide" for *drift*). The test is not "did I coin this?" but "will the reader have to stop and decode it?" Often the fix is deletion rather than substitution: "isn't seedable in any clean way" just loses "clean."
- Names that exist in the code are exempt. If a term is a class, method, column, or symbol in this repo (`FormSubmission`, `params.expect`, `rspec:claude`), keep it — it is what you would grep for. Define it at first use rather than renaming it in prose. The reverse mistake is worse: before coining a name, grep `app/` and `lib/` to see whether the thing already has one. Prose that renames an existing identifier destroys the only word you could have searched for.
- Don't name a thing after a virtue. No "honest," "clean," "healthy," "trust," "do-no-harm," "incumbent" as terms of art. Name what the thing measures or does. A loaded word smuggles in a judgment and makes the opposite case sound like a vice. Genuinely established terms of art are fine even when they sound loaded ("ground truth," "naive baseline," "trusted input" in the security sense, "health check" for the `/up` endpoint machinery). The rule is about *naming* — a quantity, a mode, a state, a heading. The same word doing ordinary work as a verb or as plain advice is fine: "validate, don't trust blindly" stays. The list above is a sample, not a closed set — "sane," "solid," "proper" fail the same way.
- No wordplay, puns, or cutesiness. A sentence whose point depends on noticing that a word is used two ways costs the reader a re-read and breaks the moment either term is renamed. Say it straight.
- Plainifying must not change what the sentence claims. Hedges are usually load-bearing: "Turbo Drive intercepts the click unless the link opts out" is **not** "Turbo Drive handles navigation." Before simplifying a factual statement, find where it was established and check the simpler version is still true there. Check the new word also attaches to the right noun: the broadcast isn't slow, the connection it arrives over is.

## Stack (TARGET — aspirational until rails-setup is complete)

> The Stack / Notable Gems / Third-Party Services blocks below describe what a **launched** project forked from rails-base looks like. On a freshly forked repo, most of this isn't wired up yet — that's what `rails-setup` does. **The final step of `rails-setup` rewrites these sections in present tense** to reflect what's actually configured (and what's been opted out). Until then, treat them as the destination, not the current state.

- Ruby 4.0.5 / Rails 8.1.3 / PostgreSQL possibly with pgvector / Kamal 2 to Hetzner Cloud (Ashburn)
- Production database: Neon (us-east-1); a continuously-running site needs a paid plan, see `docs/PROJECT_ADR.md`. Development: Docker probably `pgvector/pgvector:pg18`
- SCSS via dartsass-rails (not the default cssbundling or Tailwind)
- RSpec + FactoryBot for testing (use explicit `FactoryBot.build`/`FactoryBot.create`, no shorthand)
- RuboCop with `rubocop-rails-omakase`; Brakeman for security; Bullet for N+1 detection in dev
- Solid Queue, Solid Cache, Solid Cable installed via `bin/rails *:install` in Phase 1, backed by the primary Postgres DB
- Pagy 43+ for pagination (`Pagy::Method` in controllers, `Pagy::NumericHelpers` in helpers — NOT the old `Pagy::Backend`/`Pagy::Frontend`)

## Notable Gems (TARGET)

These are the less-common gems in the Gemfile that Claude may not assume are present:

- *(no AI client gem)* — the Gemfile deliberately ships none. `ruby_llm` for several providers, `anthropic` or `openai` for one; see the `rails-stack` skill's `references/gem-shortlist.md` § AI and LLM clients
- **flipper** / **flipper-active_record** / **flipper-ui** — feature flags
- **mission_control-jobs** — web UI for inspecting and retrying Solid Queue jobs, mounted at `/jobs` behind auth
- **ahoy_matey** — analytics/visit tracking
- **pagy** — pagination
- **rails-pg-extras** — Postgres diagnostics (`rails pg_extras:diagnose`)
- **refrigerator** — freeze app in production to detect code loading issues
- **rotp** — TOTP-based 2FA
- **resend** — transactional email delivery (dev: letter_opener)
- **rails_semantic_logger** — structured logging, ships to Better Stack in production
- **strong_migrations** — catches unsafe migrations
- **database_consistency** — audits schema vs. model agreement (uniqueness validations with no unique index, `presence` on nullable columns, mismatched foreign key types). Runs in CI as the `schema_consistency` job; configured in `.database_consistency.yml`

## Third-Party Services (TARGET — may be partially or fully opted out per D2.1)

- **Sentry** — error tracking. `Sentry.capture_exception(e)` / `Sentry.capture_message(msg)`. Config: `config/initializers/sentry.rb`
- **Better Stack** — log aggregation via `rails_semantic_logger`. Production only; dev logs to stdout
- **Resend** — transactional email. Dev uses letter_opener. Production: `config.action_mailer.delivery_method = :resend`
- **Cloudflare R2** — S3-compatible file storage (Active Storage). For uploading static assets, see the `r2-upload` skill.
- **Cloudflare AI Gateway** — all LLM calls are proxied through it, whichever provider and client the project picks. For choosing a client, gateway setup, RAG, embeddings, and pgvector usage, see the `ai-features` skill.
- **Flipper** — feature flags: `Flipper.enable(:feature)` / `Flipper.enabled?(:feature, current_user)`

## Rails 8 controller idioms

- **`params.expect`**, not `params.require(...).permit(...)`. Rails 8 idiom. The bracketed syntax (`params.expect(widget: [:name, :description])`) is what new controllers should use.
- **Array of hashes** in params is expressed with a double bracket: `params.expect(widgets: [[:name, :description]])` permits `params[:widgets]` as `[{name:, description:}, ...]`. Without the inner brackets, Rails treats it as a single hash.
- **Form re-render status**: `render :new, status: :unprocessable_content` (Rails 8). `:unprocessable_entity` is deprecated.
- **Successful destructive action** (delete/archive): `redirect_to ..., status: :see_other` is preferred (303). Rails 8's 302 default mostly works with Turbo, but 303 removes a class of subtle navigation bugs and is what Turbo documents.
- **Bad input** (param count out of range, malformed body, etc.): `head :bad_request and return`.
- **Empty response** for Turbo-only / API endpoints with no body: `head :no_content`.

## Transaction safety for side effects

A database transaction is not a logical transaction — anything outside Postgres (jobs, email, HTTP calls to Anthropic/Resend) is not protected by a rollback.

- **Jobs and mailers are already handled.** `config/initializers/active_job.rb` sets `ActiveJob::Base.enqueue_after_transaction_commit = true`, so `perform_later` and `deliver_later` defer until the transaction commits and are dropped if it rolls back. Note this is *not* Rails' default — 8.1 defaults it to `false`, and the old `config.active_job.enqueue_after_transaction_commit` setting was removed in 8.1, so setting it there is a silent no-op.
- **Everything else** — third-party API calls, cache invalidation, webhooks — goes in `ActiveRecord.after_all_transactions_commit { ... }` (Rails 8, no gem needed). It runs the block immediately when there is no open transaction, so it is safe to call unconditionally.
- Prefer both of the above over `after_commit` model callbacks when the side effect belongs to a use case rather than to the record's lifecycle.

## Agent teams

If experimental agent teams are enabled in this session (see your global settings), proactively suggest spinning one up when work is genuinely parallelizable across model/controller/view/spec layers. Don't wait to be asked. For the role split, skill loading per role, dispatch lifecycle, and behavioral patterns to watch for, load the `agent-team` skill before spawning.

## Git Commits

Only commit when explicitly asked. When a chunk of work is done and the user moves on to something else, stop and ask before making further commits. Don't `git push` or trigger deploys — the user does that.

## Deploying

Deploys happen via GitHub Actions on push to `main`. For the full deploy + post-deploy verification workflow (Sentry, BetterStack, smoke tests, rollback, Kamal admin commands like `kamal app logs` / `kamal app exec`), see the `deploy-and-verify` skill.

## Production Env Vars

Production env vars (Rails master key, DB URL, Sentry/Resend/R2/Anthropic credentials, etc.) are set as GitHub Actions secrets. For the authoritative list and how to provision each service, see the `rails-setup` skill.

## When to Add New Gems

Before adding a gem: Is this in Rails core already? Can I write 50 lines instead? Is it actively maintained, minimal in dependencies, and widely downloaded?

Red flags: no updates in a year, many unanswered issues, under 10K downloads/day, incompatible with Rails 8, or requires architecture changes.

Good candidates: complex domains (payments, image processing), well-maintained, popular, minimal deps.

When the answer is "yes, we need one," load the `rails-stack` skill — `references/gem-shortlist.md` lists vetted candidates by problem, starting with the cases Rails 8 already handles without a gem.

## Gotchas — where to look

Each cluster of gotchas has a home in a skill (which loads on demand
when the relevant work is happening), rather than living here.

| When you're doing... | Load |
|---|---|
| Anything in `config/`, the Dockerfile, or Kamal/deploy infra | `rails-stack` skill § `configuration.md` |
| Adding, choosing, or configuring a gem; local dev broken (Postgres, dartsass, `bin/dev`) | `rails-stack` skill |
| Writing or fixing a migration | `strong-migrations-pg18` skill |
| Anything Turbo / Hotwire / Stimulus / system specs | `rails-turbo` skill |
| Running or debugging specs | `rails-testing` skill |
| Anything Cloudflare AI Gateway / Anthropic / pgvector / RAG | `ai-features` skill |
| Keying a hash, grouping rows, reconciling data from another system, or a script that writes a file other code reads | `ruby-lookups-and-grouping` skill |
| R2 uploads | `r2-upload` skill |
| Auth (signup / signin / password reset / rack-attack) | `rails-authentication` skill |
| Deploys / Sentry / BetterStack post-deploy verification | `deploy-and-verify` skill |

The few items that don't fit any of the above:

- Dev DB connects via TCP (`host: localhost`), not Unix socket — Docker Postgres has no socket at `/tmp`.
- `.env` file required: `cp .env.example .env` (gitignored; see `.env.example` for vars).
- `.mcp.json` is project-scoped and gitignored. Copy `.mcp.json.example` if MCP servers aren't configured.

### Supervising a backgrounded `rails runner` job

`bin/rails runner path/to/script.rb` replaces its own command line with the **absolute path of the script and nothing else** — the words `ruby`, `bin/rails` and `runner` are gone. So checks like `pgrep -f ruby` report a running job as absent.

Capture the PID at launch and ask the kernel instead:

```bash
bin/rails runner foo.rb > foo.log 2>&1 &
echo $! > foo.pid

kill -0 "$(cat foo.pid)" && echo alive   # exit 0 means the process exists
ls -l foo.log                            # or: is the output still growing?
```

If all you have is a name, `pgrep -f <script-basename>` should match — but a zero result there means "didn't find it," not "it's gone."

### Database reset

```bash
rails db:reset                                    # development: drop + create + migrate + seed
rails db:reset RAILS_ENV=test                     # test
rails db:drop db:create db:migrate RAILS_ENV=test # skip seeds
```

If `db:drop` fails with "database is being accessed by other users," `pkill -f "bin/dev"` first.
