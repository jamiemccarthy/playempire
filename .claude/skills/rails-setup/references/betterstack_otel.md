# BetterStack OpenTelemetry — Rails app traces + AI Gateway spans

BetterStack supports OTel ingestion on the free tier alongside Vector
log shipping (which is the separate "Logs & Metrics → Docker" source
created in `services_signup.md`). OTel ingestion gives you two
useful, optional capabilities:

1. **Rails app traces** — controller spans, DB query spans, outbound
   HTTP spans. Ships from the Rails app via the OpenTelemetry SDK.
2. **Cloudflare AI Gateway spans** — one span per AI request the
   gateway proxies, with model, provider, token usage, cost estimate,
   and latency. Configured entirely in the Cloudflare dashboard with
   no Rails code involved.

Both are optional. Skip if not using LLM-heavy features or if log
shipping alone is sufficient.

## 1. Create the BetterStack OTel source

Telemetry → Sources → New source → choose **OpenTelemetry** as the
platform. From the resulting source detail page note **two** values:

- `SOURCE_TOKEN` (for `Authorization: Bearer`)
- `INGESTING_HOST` (a hostname like `sXXXXXX.eu-nbg-1.betterstackdata.com`)

You can use one source for both Rails traces and AI Gateway spans, or
create two sources (one per producer) for isolation. The AI Gateway
source's token + host are kept as a local reference; they go into the
Cloudflare dashboard (Step 3 below), not into Rails env vars.

## 2. Wire up Rails OTel

Add to `Gemfile`:

```ruby
gem "opentelemetry-sdk"
gem "opentelemetry-exporter-otlp"
gem "opentelemetry-instrumentation-rails"
gem "opentelemetry-instrumentation-active_record"
gem "opentelemetry-instrumentation-net_http"
```

Add to `.env` (dev): leave blank so OTel doesn't activate locally.

```
BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN=
BETTERSTACK_OTEL_RAILS_INGESTING_HOST=
```

Create `config/initializers/opentelemetry.rb`:

```ruby
require "opentelemetry/sdk"
require "opentelemetry/exporter/otlp"
require "opentelemetry/instrumentation/rails"
require "opentelemetry/instrumentation/active_record"
require "opentelemetry/instrumentation/net/http"  # gem: net_http; require: net/http; class: Net::HTTP

if ENV["BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN"].present?
  OpenTelemetry.logger.level = Logger::WARN  # suppress "successfully installed" INFO lines at boot

  OpenTelemetry::SDK.configure do |c|
    c.service_name = "myapp"
    c.use "OpenTelemetry::Instrumentation::Rails"
    c.use "OpenTelemetry::Instrumentation::ActiveRecord"
    c.use "OpenTelemetry::Instrumentation::Net::HTTP"

    c.add_span_processor(
      OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(
        OpenTelemetry::Exporter::OTLP::Exporter.new(
          endpoint: "https://#{ENV['BETTERSTACK_OTEL_RAILS_INGESTING_HOST']}/v1/traces",
          headers: { "Authorization" => "Bearer #{ENV['BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN']}" },
          compression: "gzip"
        )
      )
    )
  end
end
```

**Why the `require`s run unconditionally**: the SDK.configure block is
gated on the env var, so OTel is never installed in dev/test where the
token is blank. The `require`s themselves load even with blank token —
that way a smoke spec at `spec/initializers/opentelemetry_spec.rb` can
verify every `require` path resolves (catches typos in gem→require
mapping; `net_http` gem requires `net/http`, which is non-obvious).

**The `add_span_processor` call shown above is the bare-bones shape.**
Before going to production, wrap the exporter in a `DroppingSpanProcessor`
to keep OTel volume under BetterStack's free-tier ceiling — see
"Keeping OTel volume under the free-tier ceiling" below.

## 3. Wire env vars through to production

`config/deploy.yml`:

```yaml
env:
  clear:
    BETTERSTACK_OTEL_RAILS_INGESTING_HOST: sXXXXXX.eu-nbg-1.betterstackdata.com
  secret:
    - BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN
    # ... existing secrets
```

`.kamal/secrets` (laptop only — placeholder for admin commands):

```bash
echo 'BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN=' >> .kamal/secrets
```

GitHub Actions secret: add `BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN`. The
ingesting-host hostname is non-sensitive and goes in `env: clear`, not
as a secret. See `github_secrets.md`.

Once deployed: Telemetry → Traces in BetterStack shows arriving spans.
Dashboard them with SQL — p95 request latency by controller, DB time,
error rate, etc.

## 4. Cloudflare AI Gateway → BetterStack OTel spans

Configured entirely in the Cloudflare dashboard. The gateway emits one
OTel span per request it proxies; the span carries model, provider,
input/output token counts, estimated cost, and latency. **No Rails
code change needed** — the app already routes through the gateway.

1. Cloudflare dashboard → AI → AI Gateway → your gateway → **Settings**.
2. Under **Secrets**, add `BETTERSTACK_OTEL_CFAIG_SOURCE_TOKEN` with
   the BetterStack source token value.
3. Under **OTEL Exporters**, click Add:
   - **URL**: `https://<BETTERSTACK_OTEL_CFAIG_INGESTING_HOST>/v1/traces`
   - **Authorization**: select the secret you just created.
   - Save.

The token + host are stored in the Cloudflare dashboard (a secret +
a URL); they do NOT need to be in `.env`, `deploy.yml`, or GitHub
Actions. Document them somewhere safe (1Password) for later rotation.

**OTLP/JSON vs Protobuf**: AI Gateway offers both. BetterStack accepts
both. JSON is easier to debug; Protobuf saves payload bytes. At hobby
scale it doesn't matter — pick JSON.

## Keeping OTel volume under the free-tier ceiling

SolidQueue's default polling busts BetterStack's OTel free tier — 1 GB
a month, which polling alone pushes past at ~600 MB/day, often before
the first real user. This is billed **per span**, so emitting fewer
spans is a direct, proportional saving.

Two changes fix it. They go together — the queue.yml bump reduces the
source rate; the initializer filter drops what slips through. Do both
before the first prod deploy.

**This does not reduce Neon compute costs.** See "What this does not
fix" below before assuming otherwise.

### 1. Bump SolidQueue polling intervals in `config/queue.yml`

Rails 8's defaults are aggressive: dispatchers poll every 1 s, workers
every 0.1 s. With OTel's ActiveRecord instrumentation enabled, every
poll cycle emits a span — hundreds of spans per second per process,
none of which carry signal. They're just "is there a job ready?"
lookups against `solid_queue_ready_executions` and
`solid_queue_scheduled_executions`.

Tune the intervals up. The recommended values:

```yaml
default: &default
  dispatchers:
    - polling_interval: 10   # was 1 by default
      batch_size: 500
  workers:
    - queues: "*"
      threads: 3
      processes: <%= ENV.fetch("JOB_CONCURRENCY", 1) %>
      polling_interval: 2    # was 0.1 by default

development:
  <<: *default
test:
  <<: *default
production:
  <<: *default
```

This alone reduces queue-related OTel volume by ~95%.

**The trade-off is job-start latency.** Workers now wake up to 2 s
late; dispatchers (for scheduled jobs) up to 10 s late. For a hobby
project where "jobs" means async emails, AI imagine pipelines, or
periodic sweepers, that's invisible. For anything user-facing on the
hot path — a job that fires on form submit and the user is waiting on
the result — 2 s feels long.

If you need lower latency on a specific queue while keeping the slow
default everywhere else, give that queue its own worker block with a
tighter `polling_interval`:

```yaml
workers:
  - queues: "*"
    threads: 3
    processes: <%= ENV.fetch("JOB_CONCURRENCY", 1) %>
    polling_interval: 2
  - queues: interactive   # high-priority queue
    threads: 2
    processes: 1
    polling_interval: 0.2
```

### What this does not fix: Neon compute

> This skill is deleted after launch. The lasting copy of this reasoning is
> `docs/PROJECT_ADR.md` § "The free tier does not cover an always-on site";
> keep the two in agreement if you change either.

Polling intervals are the wrong lever for Neon's bill, because Neon
does not charge per query. It charges **compute size × time not
suspended** (CU-hours). A suspended compute accrues nothing; a running
one accrues at the same rate whether it is serving thousands of queries
or one.

Suspension is the only thing that saves money, and it needs a window of
**complete** database silence — 5 minutes on the Free plan, where it is
mandatory and not configurable; a setting you choose on paid plans.

Every piece of the Solid trio polls far more often than that:

| Poller | Default | Bumped | vs. a 5-minute suspend window |
|---|---|---|---|
| Solid Cable listener | 0.1 s | *(usually left alone)* | 3000× too often |
| SolidQueue workers | 0.1 s | 2 s | 150× too often even bumped |
| SolidQueue dispatchers | 1 s | 10 s | 30× too often even bumped |

Any single one of them keeps the compute awake permanently. Bumping
0.1 s to 2 s cuts query count twentyfold and idle time not at all, so
CU-hours are unchanged. **A running app with the Solid trio on Neon
never lets Neon sleep, at any polling interval.**

That sets a floor: a compute that never suspends costs its size × ~730
hours a month. At the smallest size that is ~180 CU-hours, which is
already over the Free plan's allowance (100 CU-hours per project as
published; the figure has changed before, so check it). An always-on
app cannot fit Neon's free tier by tuning.

What actually reduces CU-hours:

- **Stopping the app.** Shutting down the VM overnight and when idle is
  what makes a Free-plan project viable — nothing polls, so the compute
  suspends and stays suspended.
- **Moving the Solid trio off Neon**, onto Postgres on the app's own
  server, so Neon sees only real user traffic and can suspend between
  visits.
- **Accepting the cost** as the price of an always-on site, which for a
  hobby project is often the right call — and it is a fixed cost per
  database, so several small sites sharing one Neon project split it.

Check the compute's configured min/max CU before assuming load affects
the bill. A fixed-size compute costs the same busy or idle.

### When to restore the defaults

The bumped intervals buy OTel volume and cost job-start latency. That
is the whole trade. If the project moves to a paid BetterStack tier
where 1 GB/month isn't the constraint, walk them back toward the Rails
defaults:

| Tier | dispatchers | workers | Why |
|---|---|---|---|
| BetterStack OTel free (default in this skill) | 10 s | 2 s | Survives the 1 GB/month ceiling |
| BetterStack paid (hobby) | 5 s | 1 s | Latency-conscious without going wild |
| Production with SLAs | 1 s | 0.1 s | Rails defaults; matches user expectation of "instant" |

If the project ships no OTel spans at all — no `opentelemetry` gems, no
BetterStack source token — then nothing is being saved and the Rails
defaults are fine. Confirm by grepping `Gemfile.lock`; a project can
outlive the reason its intervals were bumped.

Keep the matching `DroppingSpanProcessor` filter in place either way —
even on paid tiers, dropping pure polling-noise spans saves money and
keeps dashboards readable. Filter is cheap; restoring polling latency
is what costs.

For a project that does very little background work, running `bin/jobs`
intermittently rather than always-on removes the polling entirely — and
unlike the interval bump, that one does help Neon, because it creates
real silence.

### 2. Drop the high-frequency SolidQueue spans at the OTel processor

Even with bumped polling intervals, the remaining `SolidQueue::ReadyExecution`
and `SolidQueue::ScheduledExecution` lookups generate spans with no
diagnostic value. Filter them out before they reach the exporter by
wrapping `BatchSpanProcessor` in a custom processor:

```ruby
# config/initializers/opentelemetry.rb

# High-frequency SolidQueue models that produce noisy spans.
# ActiveRecord instrumentation puts the model in span.name for raw queries
# ("SolidQueue::ReadyExecution query") and in attributes["code.namespace"]
# for transactions (e.g. ActiveRecord.transaction). Both shapes must be
# checked or you'll miss ~half the spans.
DROPPED_SOLID_QUEUE_CLASSES = %w[
  SolidQueue::ReadyExecution
  SolidQueue::ScheduledExecution
].freeze unless defined?(DROPPED_SOLID_QUEUE_CLASSES)

# Wraps another SpanProcessor and drops spans matching the predicate.
# Filtering happens in on_finish only — on_start forwards unconditionally
# because BatchSpanProcessor just registers the span there (no export yet).
class DroppingSpanProcessor
  def initialize(inner, &drop_if)
    @inner = inner
    @drop_if = drop_if
  end

  def on_start(span, parent_context) = @inner.on_start(span, parent_context)

  def on_finish(span)
    @inner.on_finish(span) unless @drop_if.call(span)
  end

  def shutdown(**kwargs)    = @inner.shutdown(**kwargs)
  def force_flush(**kwargs) = @inner.force_flush(**kwargs)
end

# Then inside OpenTelemetry::SDK.configure:
#
#   exporter = OpenTelemetry::Exporter::OTLP::Exporter.new(...)
#
#   c.add_span_processor(
#     DroppingSpanProcessor.new(
#       OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(exporter)
#     ) { |span|
#       DROPPED_SOLID_QUEUE_CLASSES.any? do |klass|
#         span.name.start_with?(klass) ||
#           span.attributes&.dig("code.namespace") == klass
#       end
#     }
#   )
```

The `unless defined?(...)` guard on the constant survives Rails dev
autoload reloads of the initializer.

#### What this drops, and what it deliberately keeps

The two-class default drops **only the polling lookups**. These still
come through:

- `SolidQueue::Job` — the actual queueing/claiming/completing
  lifecycle; valuable diagnostic data.
- `SolidQueue::ClaimedExecution`, `SolidQueue::FailedExecution`,
  `SolidQueue::Process`, `SolidQueue::Semaphore` — relatively
  low-volume, useful for diagnosing job behavior in production.

That's the right trade-off for most apps: you keep "did the job
actually run?" visibility, you drop the constant "is there work?"
noise.

#### Candidates to add if you still bust the free tier

If post-deploy traces show some other source dwarfing useful spans,
extend `DROPPED_SOLID_QUEUE_CLASSES` (or rename it once it's covering
non-queue classes). Realistic candidates and what each costs you:

| Class | Why you might drop it | What you lose |
|---|---|---|
| `SolidQueue::Process` | Worker heartbeat updates run every few seconds per process | Visibility into worker liveness; you'd have to read VM-level container logs instead |
| `SolidQueue::Semaphore` | Per-job concurrency tracking; spans every claim/release | Concurrency-limit debugging when a job class isn't honoring `limits_concurrency` |
| `SolidQueue::ClaimedExecution` | One span per job-claim | "Job was claimed by worker X at time Y" — useful when diagnosing why a job stalled |
| `SolidCache::Entry` (if Solid Cache is also Postgres-backed) | Every cache read/write hits the DB and spans | Cache hit/miss visibility; usually low-signal anyway |
| `Ahoy::Event` / `Ahoy::Visit` (if using ahoy_matey) | One span per tracked page view | Visit-tracking visibility from OTel; Ahoy's own dashboard still works |

Add to the list cautiously and only after observing the actual span
mix in BetterStack's dashboard. Don't preemptively drop everything.

## Verification

- Hit a few requests against production.
- Telemetry → Traces in BetterStack → confirm Rails spans appear (from
  the SDK) and CF AI Gateway spans appear (from the gateway).
- For the gateway spans: model, provider, prompt_tokens,
  completion_tokens, cost_estimate, and latency_ms should all be
  populated.
