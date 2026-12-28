# Configuration facts that bite

Settings in this app that are non-obvious, load-bearing, or both. Each one has
cost someone a debugging session. This is the "why is it like that" reference,
not a setup checklist.

Much of it is stated flatly, because it rests on three things that are true of
this project: one Postgres database serves both the app and the Solid tables,
Cloudflare terminates TLS in front of the origin, and Active Storage is backed
by R2. Each section below says which of the three it depends on. Change one and
the settings it justified change with it.

Read before changing anything in `config/`, the `Dockerfile`, or the Kamal
deploy configuration.

## The Ruby version: pinned locally, a series in CI

`.ruby-version` names an exact patch release, and `ARG RUBY_VERSION` in the
`Dockerfile` must name the same one, so the production image and local
development run identical Ruby. Nothing checks that the two agree; bump them
together.

CI does not install that exact patch. Every workflow job sets Ruby up through
the local composite action `.github/actions/setup-ruby`, which reads the
major.minor series out of `.ruby-version` (`4.0.10` → `4.0`) and hands that to
`ruby/setup-ruby`, which installs the newest patch of the series. The reason:
newer GitHub runner images (`ubuntu-26.04`, which `ubuntu-latest` pointed at
as of 2026-11-14) have prebuilt Ruby for only the latest patch of each series, so an exact
pin fails with `Unavailable version 4.0.x for ruby on ubuntu-26.04` the day a
newer patch ships.

Consequences:

- CI can run a newer patch than production. Patch releases are bug and
  security fixes, so this is accepted; when CI's log shows a newer patch than
  `.ruby-version`, that is the cue to suggest upgrading to it.
- A minor-version upgrade (4.0 → 4.1) is still made in `.ruby-version`, and CI
  follows it.
- Don't put `ruby-version:` directly on a `ruby/setup-ruby` step, and don't call
  `ruby/setup-ruby` from a workflow without the composite action — either one
  brings back the exact pin.

### Upgrading Ruby

**Ask the user first, every time, even for a point release** (4.0.10 to 4.0.11).
A minor release (4.0 to 4.1) can break gems and app code, and is a project of
its own. Read its release notes, check that the gems support it, and don't
suggest one that is only days old. If the reason is a vulnerable gem that came
with Ruby, there is usually a smaller fix: `references/security-updates.md`
§ "When the vulnerable gem came with Ruby".

1. **Check that the production image exists:** `docker.io/library/ruby:<new>-slim`,
   which the `Dockerfile` builds from.
2. **Ask before installing it on the user's computer:** `brew upgrade ruby-build`,
   then `rbenv install <new>`. It compiles Ruby, which takes several minutes and
   keeps the CPU busy.
3. **Find every mention of the old version:**

   ```bash
   git grep -nP '\b4\.0\.10\b'
   ```

   Change the ones that say what this project runs: `.ruby-version`,
   `ARG RUBY_VERSION` in the `Dockerfile`, the README, CLAUDE.md, and
   `docs/PROJECT_ADR.md`. Leave the ones that record what was true at the time
   ("checked 2026-12-16 on Ruby 4.0.10"), and examples that only show what a
   version number looks like. For a minor release, search for the old series
   too: `git grep -nP '\b4\.0\b'`.
4. **Run `bundle install`, then the specs and linters.**
5. **Remove `Gemfile` lines that overrode a built-in gem** (`psych`) if the new
   Ruby ships the fixed version.
6. **Commit it by itself**, as CLAUDE.md § "Git Commits" allows, and tell the
   user to push.

## Active Storage and R2

Both settings here exist because the store is R2 — `grep -n 'service:'
config/storage.yml` says whether it still is. Against real S3 both are wrong:
S3 wants a genuine region, and rejects path-style addressing on newer buckets.

**`region: auto` is hardcoded in `config/storage.yml`, not read from an env
var.** The AWS SDK validates the region *before* it honors a custom
`endpoint`, so an empty `AWS_REGION` raises `MissingRegionError` at boot
rather than at first upload.

**`force_path_style: true` is required for R2.** Without it the SDK builds
virtual-host-style bucket URLs that R2 doesn't serve.

For building asset URLs, see the `r2-upload` skill — the short version is that
`ActiveStorage.asset_host` isn't a real reader and you want
`Rails.application.config.active_storage.asset_host`.

## Assets and the Docker build

**The `.gitignore` entry for built assets must be the glob form**,
`/app/assets/builds/*`. Without the trailing `/*`, the `!.keep` exception below
it is inert, the directory doesn't exist in a fresh clone, and the Docker build
fails somewhere much less obvious.

**The stylesheet entry point is `application.scss`**, not `.css`. dartsass
compiles from the `.scss`; a `.css` file of the same name silently wins in
Propshaft's load path and your styles stop updating.

**CI builds CSS in a step of its own; `db:test:prepare` does not do it.**
`app/assets/builds/` is gitignored, so a fresh checkout has no compiled CSS.
dartsass-rails hooks `dartsass:build` onto `assets:precompile` and onto
`test:prepare`, but `.github/workflows/ci.yml` runs `db:test:prepare`, which
is a different task — so both spec jobs there run `bin/rails dartsass:build`
first. Without that step, a layout using `stylesheet_link_tag :app` renders no
`<link>` tags at all, since `:app` lists whatever is in the builds directory
rather than looking up a name, and the specs pass against entirely unstyled
pages. A named `stylesheet_link_tag "admin"` raises `The asset 'admin.css' was
not found in the load path` instead, which is usually how the empty directory
gets noticed.

**`assets:precompile` in the Dockerfile runs under a row of dummy env vars, and
the list grows as you add gems.** Precompilation boots Rails in production
mode, which eager-loads the whole app — every initializer, and
`config/storage.yml`. Any gem that validates its configuration at boot fails
here, even though the build has no real credentials: the master key is
deliberately not a build argument, and everything else is resolved through
`.kamal/secrets-common` and only exists at runtime.

The current set is `DATABASE_URL`, `SECRET_KEY_BASE_DUMMY`, `AWS_BUCKET`,
`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `CLOUDFLARE_ACCOUNT_ID`, with
`dartsass:build` named explicitly ahead of `assets:precompile` so a Sass error
fails the build loudly instead of yielding a missing stylesheet at runtime. The rule below is
what matters when the list grows.

**The rule to carry forward:** a new gem that reads an env var at boot needs a
dummy value added here, or the next image build breaks — usually with an error
from deep inside the gem that doesn't mention Docker. The
`AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` pair is the instructive case: it
isn't there for correctness but for speed, because `aws-sdk-s3` otherwise falls
back to EC2 instance-metadata lookup and spends 60+ seconds timing out.

`SECRET_KEY_BASE_DUMMY` has a second consequence: **any initializer that reads
`Rails.application.credentials` must guard on
`ENV["SECRET_KEY_BASE_DUMMY"].blank?`**, or it raises during the image build.

## Background jobs

**`SOLID_QUEUE_IN_PUMA: true` must be in Kamal's `env.clear`.** `config/puma.rb`
gates `plugin :solid_queue` on that variable. Without it jobs enqueue normally
and never run — no error, just a queue that grows.

**Solid Queue's and Solid Cache's `connects_to` belongs in
`config/application.rb`, never in `config/environments/*.rb`.** Environment
files load *after* application.rb and re-override the setting, which is
confusing precisely because putting it there looks more correct.

It currently reads `:primary`, and that part is a fact about this project
rather than a rule: the queue and the cache share the app's database. Moving
either onto its own database is a normal thing to do once write volume
justifies it, and `connects_to` then names that database instead. Where the
setting lives does not change — application.rb, for the reason above.

### Watching the queue from outside it: `GET /up/jobs`

A stuck worker thread fails as silently as a missing `SOLID_QUEUE_IN_PUMA`:
with Solid Queue inside Puma (one process, a few threads), a few jobs that
never return hold every thread, `/up` stays green because web threads are
fine, and Sentry hears nothing because nothing runs or raises. In one fork the
queue sat stalled for eight days this way. **Anything that checks on the queue
must not run in the queue:** a recurring "is the queue OK" job is silenced by
the jam it should report. And folding the check into `/up` would make Kamal's
deploy health check fail, blocking the deploy that would fix it.

So a web thread answers `GET /up/jobs` by reading Solid Queue's tables, for an
uptime monitor to poll. It answers 200 `ok`, or 503 `unhealthy`. The path is
public, since an uptime monitor has to reach it, so the response doesn't say
which check failed. Each failure goes to the log at error level as
`/up/jobs: <problem>`, and in production that log is in Better Stack.
`Rails::Rack::SilenceRequest` (`config.silence_healthcheck_path`, below) mutes
only lines below error level, so these lines still get through. The checks:

| Check | Fails when | Catches |
|---|---|---|
| Processes alive | No `SolidQueue::Process` of kind `Worker`, `Dispatcher` or `Scheduler` has heartbeated within `SolidQueue.process_alive_threshold` (5 minutes by default) | The supervisor or one of its processes dead; no recurring jobs being enqueued |
| Queue moving | The oldest `SolidQueue::ReadyExecution` is older than 30 minutes (ready rows hold only jobs due now) | Every thread busy or stuck |
| Nothing overdue | A `SolidQueue::ClaimedExecution` is older than its job class's `max_runtime` (an `ApplicationJob` `class_attribute`, default 1 hour) | One stuck thread, before it starves the rest |

This project has it (adopted 2026-11-22). The reference copies are in this
skill's `references/job_queue_health/`, and live here:

| Reference | Lives at |
|---|---|
| `job_queue_health.rb` | `app/queries/job_queue_health.rb` |
| `jobs_controller.rb` | `app/controllers/health/jobs_controller.rb` |
| `jobs_spec.rb` | `spec/requests/health/jobs_spec.rb` |

The reference copies are the template's, for an app with one worker. This app
has a second one that only draws animations (`config/queue.yml`), so its
`JobQueueHealth` doesn't count that worker as the main one, and a stalled job's
message names its queue. Change the files in `app/` and `spec/`, not the copies.

plus three one-line edits:

- `app/jobs/application_job.rb`: `class_attribute :max_runtime, instance_accessor: false, default: 1.hour`, with a comment saying `GET /up/jobs` reports a run longer than this as stuck.
- `config/routes.rb`, next to `/up`: `get "up/jobs" => "health/jobs#show", as: :jobs_health_check`
- `config/environments/production.rb`: `config.silence_healthcheck_path = %r{\A/up(/jobs)?\z}` in place of `= "/up"`. `Rails::Rack::SilenceRequest` matches with `===`, so a Regexp works.

The spec needs the Solid Queue tables in the test database; here they are in
`db/schema.rb`, since Solid Queue shares the primary database.

BetterStack polls `https://playempire.net/up/jobs` every 30 minutes, in a
monitor separate from the one on `/up` (checked 2026-12-18; BetterStack's
monitor list is authoritative). Without that monitor a stalled queue would go
unreported: installing the endpoint doesn't create one.

Rules for living with it:

- **A job meant to run long sets `self.max_runtime = …`.** If it also has
  `limits_concurrency duration:`, tie both to the same constant.
- **Keep it apart from `/up`.**
- The controller is built on `ActionController::Base`, as
  `Rails::HealthController` is, so no session, sign-in or `allow_browser`
  filter runs. It skips Ahoy's `track_ahoy_visit` and `set_ahoy_request_store`;
  the spec sends a browser User-Agent to prove the skip, because Ahoy already
  ignores rack-test's agent as a bot's. A project that removes Ahoy deletes
  those two lines.
- Its `rescue_from StandardError` answers the same bare 503 and logs the
  error's class and message as `/up/jobs: check raised …`.
- To have the alert itself say what failed, the alternative is a token the
  monitor sends, compared with `ActiveSupport::SecurityUtils.secure_compare`
  against an environment variable. That would let the 503 body list the
  failed checks again, but it adds one more production secret. This project
  chose the bare 503 on 2026-11-22.
- More worker threads don't replace it: they only make a jam take longer to
  arrive.

First queries on a suspected jam, from a production console: claimed
executions with their job class and `created_at`
(`SolidQueue::ClaimedExecution.joins(:job).pluck("solid_queue_jobs.class_name", :created_at)`),
and the oldest ready execution (`SolidQueue::ReadyExecution.minimum(:created_at)`).

A second watcher is possible but not built: a Sentry cron monitor fed by a
recurring job that checks in every 15 minutes. Missing check-ins are
themselves the alarm, so it also works from outside the queue. Check Sentry
Crons' free allowance on Sentry's pricing page before adding it.

### Adding a step to an existing import

An import that skips a download it has already seen (by ETag, `Last-Modified`
or a content hash) runs a newly added step only when the source next changes.
Until then, every existing environment — development included — has nothing
from the new step, and a page that reads what it stores shows empty results
that look like a bug in the new code.

If anything reads what the new step stores, ship a one-off backfill with it
that replays the step over the archived downloads (or the current source), and
say in the change which environments need it run.

## `config.x`: an unset setting is an empty, truthy object

`config.x.<name>` for a name nothing set returns an empty
`ActiveSupport::OrderedOptions`, not nil, so that nested settings
(`config.x.a.b = 1`) work. It is truthy, and `.to_f` / `.to_i` on it return
nil. So `config.x.foo || default` never falls back, and
`sleep(config.x.pause.to_f)` sleeps forever, which is how the eight-day stall
above began: the setting was set only in `test.rb`.

- A number or string with a fallback: `config.x.foo.presence || default`. An
  empty `OrderedOptions` is blank, so it falls back; a set `0` is not blank, so
  it stays `0`.
- A boolean flag: compare explicitly, `config.x.enable_thing == true`. Not
  `.presence`: `false.presence` is nil, so a set `false` would fall back.
- **Specs:** exercise the unset case with what Rails really returns,
  `allow(Rails.application.config.x).to receive(:foo).and_return(ActiveSupport::OrderedOptions.new)`,
  or run the code in an environment that leaves it unset. Stubbing `nil` tests
  a value Rails never produces. This matters most when only `test.rb` sets the
  value: the suite then never sees the unset path that production runs.

Checked against Rails 8.1.4 (2026-11-22).

## `config/database.yml` and `DATABASE_URL`

**`DATABASE_URL` is merged over the `primary` entry only.** Every other named
entry in the `production:` block keeps whatever this file gives it. Booting
production with `DATABASE_URL=postgresql://urluser:urlpass@urlhost/urldb`
resolves the four entries like this:

```
primary   host: urlhost    username: urluser   database: urldb
cache     host: localhost  username: postgres  database: <app>_production_cache
queue     host: localhost  username: postgres  database: <app>_production_queue
cable     host: localhost  username: postgres  database: <app>_production_cable
```

Rails builds a non-primary entry's URL from a variable of its own —
`CACHE_DATABASE_URL`, `QUEUE_DATABASE_URL`, `CABLE_DATABASE_URL` — and this
project sets none of them. That is fine only because the `connects_to` override
above routes all three at `:primary`, so those entries are never connected to.
Moving the queue or the cache onto its own database means supplying its URL as
well as changing `connects_to`.

For the primary entry the consequence is that nothing written under it survives
— host, username, password and database name all come from the URL. So it
carries no credentials, just a comment saying why. A `username` or `password`
sitting there reads like a secret someone forgot to provision, and the obvious
repair — adding an `<APP>_DATABASE_PASSWORD` GitHub secret — puts a live
database password somewhere nothing reads and nothing rotates.

Measured against Rails 8.1 in 2026-08. To re-check:

```bash
RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 DATABASE_URL=postgresql://u:p@h/d \
  bin/rails runner 'ActiveRecord::Base.configurations.configs_for(env_name: "production").each { |c| p [c.name, c.configuration_hash.slice(:host, :username, :database)] }'
```

## HTTPS, hosts, and the health check

This section assumes something terminates TLS in front of the app — Cloudflare
here, though any proxy doing the same job works the same way. Put the app
somewhere it speaks TLS itself, or serves plain HTTP with nothing in front, and
`assume_ssl` stops being a configuration detail and becomes a security bug: the
app then treats every request as having arrived securely, including the ones
that did not.

**`config.assume_ssl = true` is required behind Cloudflare.** Cloudflare
terminates TLS and forwards plain HTTP; without this, `force_ssl` sees an
insecure request and redirects forever.

**`/up` must be excluded from both `force_ssl` and `host_authorization`.**
Kamal's health check sends no `Host` header and speaks plain HTTP. Excluding it
from only one of the two produces a container that deploys, passes locally, and
fails health checks in production.

**`config.hosts` needs the regex form for subdomains**:
`/.*\.yourdomain\.com/`. The string form matches one exact host.

## `Cache-Control` on signed-in pages: `private, no-store`

Rails normalizes a `Cache-Control` header you set yourself. With `no-cache` in
it, Rails keeps only `public` and the extras, so
`response.set_header("Cache-Control", "private, no-cache")` goes out as plain
`no-cache` — and `no-cache` alone means "revalidate before use", which still
lets a cache store the response. For "never keep this signed-in page in any
cache", send `private, no-store`; Rails keeps `private` next to `no-store`
(`ActionDispatch::Http::Cache::Response`, checked on Rails 8.1.3, 2026-10-27).
Pin it with a request spec that asserts the exact header on any page that has
to stay out of caches.

## Cloudflare and the firewall

**Cloudflare SSL mode must be Full (strict).** Not Flexible, not Full.
Flexible makes Cloudflare talk plain HTTP to the origin, which combined with
`assume_ssl` above means the app believes every request is secure when it
isn't.

**The real client IP comes from `CloudflareRealIp`**
(`app/middleware/cloudflare_real_ip.rb`, inserted before
`ActionDispatch::RemoteIp` in `config/application.rb`). The template copy and
its spec are `references/cloudflare_real_ip.rb` and
`references/cloudflare_real_ip_spec.rb` in this skill. A request reaches Puma
through four hops — browser, Cloudflare edge, kamal-proxy, Thruster — and each
proxy appends to X-Forwarded-For, so without the middleware Rails sees the
Cloudflare edge as the client, and rack-attack throttles and bans everyone who
shares that edge. The middleware:

- copies `CF-Connecting-IP` into both `REMOTE_ADDR` and X-Forwarded-For, but
  only when the last X-Forwarded-For entry, after skipping the one private
  address Thruster adds, is in a Cloudflare range;
- always deletes the client-supplied `Forwarded` and `Client-Ip` headers.
  `ActionDispatch::RemoteIp` reads both, and on Rails 8.1.4.1 a value that
  disagrees with X-Forwarded-For raises `IpSpoofAttackError` (checked in
  actionpack 8.1.4.1, `RemoteIp#check_ip`, 2026-11-22).

The chain Rails sees depends on every proxy in front of Puma, and no spec can
see the real one. After deploying a change to the proxies or the middleware,
check that the client addresses in the logs are visitors' addresses, not
Cloudflare ranges.

**The Hetzner firewall rule limiting 443 to Cloudflare's IP ranges is
load-bearing security, not tidiness.** The middleware's Cloudflare check stops a
client who connects to the origin directly, but it can't tell this site's
Cloudflare traffic from any other request that leaves Cloudflare's network, so
it is a second layer, not a replacement. If 443 is open to the world, anyone
who can send from a Cloudflare address (a Cloudflare Worker, for one) may be
able to set `CF-Connecting-IP` to whatever they like, and every rate limit keyed on `request.remote_ip` — including
rack-attack's login throttles — collapses. The site keeps serving normally
either way, which is why this needs checking rather than remembering:

```bash
dotenv bin/check-origin-firewall
```

It probes the origin directly, confirms DNS still resolves to Cloudflare, and —
given a read-only `HCLOUD_TOKEN` — reads the firewall rules and compares their
sources against Cloudflare's published ranges. Run it after any change to DNS,
the firewall, or the set of origins.

The `dotenv` prefix is load-bearing: the script reads the process environment
and never opens `.env` itself, so a bare `bin/check-origin-firewall` cannot read
the rules and exits 2 rather than reporting a pass it did not earn. `dotenv` is
the binstub `dotenv-rails` already installs.

## Receiving mail with Cloudflare Email Routing

Sending transactional mail and receiving mail are separate arrangements that
share a domain. If the project wants a real address people can write to —
`support@<domain>`, or a contact address on an about page — Cloudflare Email
Routing forwards it to an existing personal inbox, free, with no gem, no app
code and no mailbox to run. The transactional sender keeps doing what it does.

In the dashboard it is **Compute → Email Service → Email Routing** as of
2026-08-30; it used to sit directly under Email, and Cloudflare moves it, so
navigate rather than following this path literally.

**SPF: merge, don't replace — except in one case.** Routing adds
`v=spf1 include:_spf.mx.cloudflare.net ~all` at the name it routes, because a
forwarded message is re-sent by Cloudflare's servers and fails SPF at the
recipient if that name doesn't authorize them. A name may hold only one SPF
record — a second makes the check fail outright — so Cloudflare's own guidance
for a name that already has senders is to merge the `include:` into the
existing record, watching the limit of 10 DNS lookups per record.

The exception is a name whose record is a hardening `v=spf1 -all`, meaning no
sender is authorized at all. There is nothing to merge, and leaving it would
make every forward fail, so replacing it is right. That changes only the exact
hostname it sits on: SPF is not inherited between a domain and its subdomains
in either direction, so a `mail.` subdomain used for sending keeps its own
records — as long as Routing is enabled at the apex alone. See the next
paragraph for when that stops being true.

**A subdomain needs its own MX; enabling the apex does not reach it.** DNS
inherits nothing, so an address at `mail.<domain>` requires adding that
subdomain in the Routing UI as an entry of its own, which puts MX and SPF on
that name. Observed on a project doing exactly this (2026-08-30): the apex and
`mail.` each carry their own `route1/2/3.mx.cloudflare.net` set.

Routing **rules** match the whole address in the same way: a rule for
`name@<domain>` does not cover `name@mail.<domain>`. With both names enabled
for Routing and only the apex rule in place, mail to the `mail.` address
bounced with `550 5.1.1 Address does not exist` until it had a rule of its own
(observed 2026-10-03).

The catch is that the subdomain you add may be the one the transactional
provider sends from, and then Routing is writing SPF at a name the sender also
cares about — so check what your provider requires there, before and after.
On the project above, the only SPF at the sending subdomain is Cloudflare's
routing one, and DMARC there is the provider's with `p=none`. Provider
verification tokens are unaffected: several TXT records may share a name, and
only SPF is limited to one.

Four operational details, from Cloudflare's documentation on 2026-08-30:

- Records Email Routing manages are **locked** after onboarding and cannot be
  edited or deleted from DNS → Records until unlocked in the Routing settings.
- Disabling Routing on a name removes every record it added — MX, SPF and DKIM.
  Moving to another provider without a gap means unlocking, adding the new
  records alongside, then disabling.
- Cloudflare does not proxy SMTP. Mail records must be DNS-only, not proxied.
  Where an MX points at a proxied hostname, Cloudflare inserts a
  `_dc-mx.<hash>` record so senders reach the origin directly — surprising to
  find in a zone you did not put it in.
- Routing signs with its own DKIM selector, `cf2024-1._domainkey`, separate
  from whatever selector the sending side uses.

Everything above about Cloudflare's behaviour is from its documentation and
from read-only `dig` queries on 2026-08-30; no record was changed to test it.
The dashboard is authoritative when it disagrees.

## Core dumps

`config/deploy.yml` sets `ulimit: core=0` on the `web`, `gateway` and
`game-containers` roles, so none of them writes core dumps. The gateway has it
because it holds Empire passwords, the deity password among them. Game
containers don't inherit it from a role; `GameContainers::Docker` sets it on
each one, in `SECURITY_OPTIONS`.

A core dump is the entire contents of process memory written to a file:
`RAILS_MASTER_KEY`, the database URL, session tokens, and whatever user data was
in flight at the moment of the crash. The risk that makes this worth setting is
not an attacker with code execution on the box — they have better options — but
that a dump lands on disk and is later collected by a backup, a log shipper, or
a mounted volume, and read somewhere nothing is watching. It is secret material
at rest in a place nothing audits.

Almost nothing is given up. Ruby does not dump core for ordinary exceptions;
this only ever applied to a segfault inside a C extension, which in this stack
means `pg`, `nokogiri` or `ruby-vips`. Ruby prints its own backtrace on those
anyway.

Two things to know if you touch it. The setting lives under the role's
`options:`, which requires the `hosts:` form of the `servers:` block — the bare
list form has nowhere to hang it. And it applies per role, so accessories
defined elsewhere in the file do not inherit it; add it to each one that runs
code worth worrying about.

Verified against kamal 2.12.0 on 2026-09-13:
`Kamal::Utils.optionize({"ulimit" => "core=0"})` returns
`["--ulimit", "\"core=0\""]`, which reaches `docker run` as written.

## Two editors: Claude Code and opencode

This repo is set up to be opened in either, and most configuration is shared
rather than duplicated. CLAUDE.md § Two editors states the rules; this section
is the detail behind them. Checked against opencode 1.18.32 on 2026-10-04, and
the skills again on 2.0.30 on 2026-10-27. `opencode debug config` shows the
config files it read, and
`opencode api skill.list --param "location[directory]=$PWD"` the skills it found
(in 1.x the second was `opencode debug skill`). They are the way to re-check
after an opencode upgrade — what it reads out of `.claude/` is its choice, not
something this repo controls.

**Shared. Do not write a second copy.**

- **CLAUDE.md.** opencode loads `AGENTS.md`, then `CLAUDE.md`, then
  `CONTEXT.md`, so there is no `AGENTS.md` here and there should not be. The
  `OPENCODE_DISABLE_CLAUDE_CODE` environment variable turns that off; leave it
  unset.
- **`.claude/skills/**/SKILL.md`.** opencode scans `.claude/skills` as well as
  its own `.opencode/skills`, so every skill works in both.

**Per-editor, and has to be kept in step by hand.**

| | Claude Code | opencode |
|---|---|---|
| Secret command guard | `.claude/hooks/deny-secret-reads.py` | `.opencode/plugins/deny-secret-reads.ts` |
| Secret path denials | `.claude/settings.json` | `.opencode/opencode.json` |
| MCP servers | `.mcp.json` | none set up; they go in an `mcp` block in `.opencode/opencode.json` |

The guard is the one that matters — see the `rails-secrets` skill's
`references/command-guard.md` for the two copies and the rule about changing them
together. opencode reads neither `.claude/settings.json` nor `.mcp.json`,
so a server added to `.mcp.json` is invisible there until it is also written
into `.opencode/opencode.json` (the shape differs: `mcpServers` with
`"type": "http"` becomes `mcp` with `"type": "remote"`).

**Both editors ask before running a shell command.** `.claude/settings.json`
carries only Read denials and no Bash allowlist, so Claude Code asks.
`.opencode/opencode.json` sets `"bash": {"*": "ask"}` explicitly. With no
`bash` key, `opencode debug config` lists no shell rule at all, so it can't
show what opencode's built-in default would do; the explicit rule shows up
there as `{"action": "shell", "resource": "*", "effect": "ask"}` (opencode
2.2.5, 2026-11-24). Keep the two symmetric: a difference here means
unattended command execution in one editor and not the other, which nobody
notices until it matters. This setting governs destructive commands, not
secret disclosure. The command guard runs from a before-execution hook
(`tool.execute.before` in opencode 1.x, `execute.before` on the tool domain in
2.x), which fires ahead of the tool body whatever the permission says.

**Ruby language support in opencode depends on the `lsp` block in
`.opencode/opencode.json`** — see the next section before changing it.

## opencode's Ruby language server

`.opencode/opencode.json` carries an explicit `lsp` block, and Ruby language
support in opencode depends on it. opencode ships a built-in server whose id is
`ruby-lsp`, but it spawns `rubocop --lsp` from a *globally* installed gem,
which here would run without `rubocop-rails-omakase` and without this project's
`.rubocop.yml`. The block overrides that id with `bundle exec ruby-lsp`, which
picks up the bundled `ruby-lsp` and `ruby-lsp-rails`. Confirm with
`opencode debug lsp diagnostics <file.rb>` — real diagnostics come back tagged
`"source": "Prism"`. (Checked against opencode 1.18.25 on 2026-09-05.)

## Secrets

**Kamal reads two files.** The committed `.kamal/secrets-common` holds one
`NAME=$NAME` line per secret and no values; the gitignored `.kamal/secrets`
holds the real values on the laptop. Kamal merges them in that order, so the
laptop file wins where it defines a name, and in CI — where only
`secrets-common` exists — every name resolves from the deploy job's
environment.

**`.kamal/secrets-common` must name every key listed under `env: secret`.**
Kamal stops with `Secret 'NAME' not found` rather than skipping it. This is the
step people forget when adding a *new* secret months later. A name that is in
`secrets-common` but not in `config/deploy.yml` is ignored, so extras there are
harmless; a missing one stops the deploy before anything ships.

A name whose value is blank is *not* an error — it resolves to an empty string.
The deploy job in `.github/workflows/ci.yml` guards against that explicitly,
with a fatal list and a warning list.

Inspect the file with `bin/secrets`, never with `cat` or `grep` —
`bin/secrets names .kamal/secrets` lists what's there and
`bin/secrets check NAME .kamal/secrets` says whether a name has a value
without printing it. A blank value satisfies `kamal setup` and then fails at
runtime, so "name present" and "value present" are different questions.
Printing the file puts live credentials in the session transcript; the command
guard blocks that, whichever editor is open — `.claude/hooks/` under Claude
Code, `.opencode/plugins/` under opencode. See the `rails-secrets` skill's
`references/command-guard.md`.

**The GitHub Actions deploy job needs `environment: production`** as a
top-level key on the job. Without it, environment-scoped secrets are invisible
and the deploy fails with empty credentials rather than a missing-secret error.

**GitHub Actions has two tiers of secret, and a job sees only one of them.**
Environment secrets reach only the jobs that declare `environment: production`
— here, just `deploy`. Every other job (`test`, `schema_consistency`,
`system-test`) reads *repository* secrets instead, from Settings → Secrets and
variables → Actions → Repository secrets. A name that exists in both is
shadowed by the environment copy, and only for the deploy job.

Two things follow. First, a production credential belongs in the environment
tier, never the repository tier: repository secrets are readable by every job
on every pushed branch, including jobs from a pull request that edits
`ci.yml`. Second, the same name living in both tiers is a rotation trap — an
update applied to one copy leaves the other stale, and the jobs reading the
stale one fail at `db:test:prepare` with a decryption error that looks like a
database problem. `gh secret list` and `gh secret list --env production` print
names and last-updated dates without values, which is the quick way to spot a
stale copy.

**The way out of both is for CI to hold no production key at all.** Rails
resolves credentials per environment (`rails/application/configuration.rb:643`):
if `config/credentials/test.yml.enc` exists it is used, along with
`config/credentials/test.key`, and otherwise the shared `credentials.yml.enc`
and `config/master.key` are. So the test environment can be given its own
credentials holding only dummy values, with its key committed to the repo —
CI then needs no `RAILS_MASTER_KEY` at all, and contributors need nothing
distributed to run specs. Production is untouched: no `production.yml.enc`
exists, so it keeps falling back to the shared file.

Two consequences worth keeping in mind:

- **The env var name does not vary by environment.** `Rails.application.encrypted`
  hard-codes `env_key: "RAILS_MASTER_KEY"` (`rails/application.rb:516`), and the
  env var wins over the key file. Setting it anywhere — a CI job, a `.env` line
  — applies the production key to `test.yml.enc` and breaks decryption.
- **The fallback is per file, not per key.** A credential present in
  `credentials.yml.enc` but missing from `test.yml.enc` reads as `nil` rather
  than falling through, and raises the first time something asks for it
  (`active_record/encryption/config.rb:44`). Anything a spec reaches has to
  exist in both — the command further down enumerates that set.

A wrong key and an absent key fail differently, which is worth knowing when
reading the failure. A wrong key raises during boot, before any spec runs
(`ActiveSupport::MessageEncryptor::InvalidMessage`, from
`active_support/messages/codec.rb`). An absent key boots fine — `credentials`
reads as `nil` throughout — and fails at the first use of an encrypted
attribute, so a job that only eager-loads, such as `zeitwerk:check`, passes
either way. The fix is the same in both cases: the test environment gets its
own credentials.

**Standing up per-environment credentials**, on a project that has not done
it yet:

```bash
bin/rails credentials:edit --environment test
```

When no one is at the keyboard — an agent passing a script as the editor —
set both `VISUAL` and `EDITOR`. Rails uses `VISUAL` whenever it is
set and falls back to `EDITOR` only when it is not
(`rails/command/helpers/editor.rb`), so a `VISUAL` from the shell profile
silently wins. If that editor cannot run without a terminal it exits at once,
and Rails encrypts the untouched template and still reports "File encrypted and
saved." The result decrypts and boots, and holds no keys. So check afterwards
that the keys landed (this prints names, not values):

```bash
VISUAL=<script> EDITOR=<script> bin/rails credentials:edit --environment test < /dev/null
RAILS_ENV=test bin/rails runner 'p Rails.application.credentials.config.keys'
```

Put only dummy values in it. On a fresh fork the encryption keys are the whole
list; on an app with history, enumerate what the code actually reads rather
than guessing:

```bash
git grep -n 'Rails.application.credentials' -- app lib config spec
```

A read with `.fetch` or a trailing `!` raises when the value is absent, so
those are mandatory. A plain reader returns `nil`, which usually surfaces as a
puzzling assertion failure rather than an error — include those too. Specs
reach a wider set of names than the boot path does.

Rails deliberately skips generating a `secret_key_base` for test and
development credentials
(`rails/commands/credentials/credentials_command.rb:111`), so that one is not
needed.

Then have the user commit the key, which is the whole point of the exercise.
`credentials:edit` appends `/config/credentials/*.key` to `.gitignore` without
noticing that forty-dollar-rails already carries that rule further up the file, so grep
for every copy rather than assuming there are two:

```bash
grep -n 'credentials/\*.key\|/config/\*.key' .gitignore
```

Only `/config/credentials/*.key` can match the test key — the `*` in
`/config/*.key` does not cross a `/` — so the negation has to come after every
copy of that pattern. Extra copies of `/config/*.key` are noise, not a problem.

```
!/config/credentials/test.key
```

Confirm the negation took, with a command whose output is not ambiguous:

```bash
git status --short --ignored -uall config/credentials/
```

`??` means untracked and addable, which is what you want; `!!` means still
ignored. Avoid `git check-ignore -v` here — it exits 0 whenever any pattern
matches, negations included, so a working setup and a broken one both look
like success.

Leave `RAILS_MASTER_KEY` commented out in the `test` and `system-test` jobs in
`ci.yml`. Per the first consequence above, setting it there overrides the test
key file and breaks decryption — there is nothing to uncomment and no
repository secret to create.

Checked on Rails 8.1.3.1 in the template: with `config/credentials/test.key`
present and `config/master.key` moved out of the tree entirely, a
`RAILS_ENV=test` boot read `test.yml.enc` and the suite passed, while a
`RAILS_ENV=production` boot in the same state still resolved to
`config/credentials.yml.enc` and `config/master.key`.

## Logging

**The `semantic_logger.rb` initializer must shorten a copy of an exception, not
the exception itself.** `log.exception` is the same object that is then
re-raised, so shortening its backtrace in place shortens it for everything that
reads it later: in a failing job, Sentry's capture runs after the log line and
would get only what the log kept (checked 2026-12-21, Rails 8.1.4.1,
semantic_logger 5.1.0, sentry-rails 7.0.0).

The working shape is: `dup` the exception, define `backtrace` and `cause` on the
copy, and assign it back to `log.exception`. Two shapes that look equivalent
aren't:

- `exception.class.new(message)`: some classes' `initialize` takes no message
  (`ActiveJob::DeserializationError`) or something else
  (`ActionView::Template::Error`), and the new one loses its cause.
- `set_backtrace` on the copy has no effect on `ActionView::Template::Error`,
  which reads its backtrace from the exception it wraps (Rails 8.1.4.1, checked
  2026-12-28).

A `dup` keeps the cause with its whole backtrace, so shorten that too.
`config/initializers/semantic_logger.rb` in this repo already does it that way
— read the file rather than reconstructing it from this description.

### Log volume

Every line Vector ships counts against the BetterStack allowance, and Vector
adds the container's Docker labels to each one (about 400 characters), so the
number of lines matters as much as their length. Five settings
keep an idle site quiet (measured 2026-11-23: 2,300 web-container lines an
hour with two idle games, about half of them Solid Cable's trim job):

| Setting | Where | What it stops |
|---|---|---|
| `THRUSTER_LOG_REQUESTS: false` | `config/deploy.yml` | Thruster's second line for every request. Rails' Completed line carries the same, user agent included (`ApplicationController#append_info_to_payload`) |
| `autotrim: false`, with `SolidCable::TrimJob` every 10 minutes | `config/cable.yml`, `config/recurring.yml` | a Performing and a Performed line after every broadcast |
| `skip_before_action :track_ahoy_visit` | `Internal::` controllers, `Health::JobsController` | `[ahoy] Visit excluded` for every gateway call |
| `ScheduledJobLogging::JOBS_LOGGED_AT_DEBUG` | `config/initializers/scheduled_job_logging.rb` | Enqueued, Performing and Performed for the jobs `config/recurring.yml` runs at least hourly; failures keep their level |
| `RoutineRequestLogging::CONTROLLERS_LOGGED_AT_DEBUG` | `config/initializers/routine_request_logging.rb` | the Completed line of each successful request an open play page makes by itself: 1,440 a day per page from the heartbeat alone |

To see what is filling the log, the `deploy-and-verify` skill's
`references/log-volume.md` counts an hour of the web container's lines on the
VM, grouped by logger and message: BetterStack keeps only three days, and
nothing at all once the month's allowance is spent.

Thruster 0.1.26 has no log-level setting. Its README lists `LOG_REQUESTS`, and
any of its variables may carry a `THRUSTER_` prefix, so `THRUSTER_LOG_LEVEL`
is ignored without a warning.

**rails_semantic_logger replaces Rails' log subscribers** for Action
Controller, Active Job and the rest with its own (`swap_subscriber` in its
`engine.rb`, run in `after_initialize`), except in development, where
`config.rails_semantic_logger.semantic = false`. A patch to Rails' own
subscriber, such as `ActionController::LogSubscriber`, therefore does nothing
in production; patch `RailsSemanticLogger::<Framework>::LogSubscriber`
instead. The swap only finds a subscriber whose file has loaded by then. With
eager loading (production, CI) they all have. In a local spec run Rails' Active
Job subscriber loads later and stays attached, which is why
`scheduled_job_logging.rb` requires `active_job/log_subscriber` first.
