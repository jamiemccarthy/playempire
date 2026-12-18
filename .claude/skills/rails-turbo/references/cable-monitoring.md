# Monitoring Action Cable in production

Once a WebSocket is established, ordinary request monitoring mostly stops
seeing it. The HTTP logs record the upgrade handshake and nothing after it.
Sentry does a little better than that — it captures exceptions raised inside
channel code, and times each channel action at whatever `traces_sample_rate` is
set to — but three things stay invisible: whether broadcasts are still being
delivered, how late they are, and how many clients are connected.

This is **opt-in copy-in code**, not part of the template. Add it to a project
once it has WebSocket traffic worth watching. Nothing here needs a new gem or
a new service — the numbers go out as structured log lines, and Better Stack
charts and alerts on them.

## What gets measured

| Number | Answers | Where it comes from |
|---|---|---|
| Action duration | Is a channel action slow? | `perform_action.action_cable` notification |
| Delivery lag | Are broadcasts still arriving, and how late? | A timestamped message sent to the app itself each minute |
| Connection count | How many clients are attached, and to which process? | `ActionCable.server.connections.length` |
| Broadcast volume | How much traffic is going through the cable? | `solid_cable_messages` row counts, in PgHero |

**Delivery lag is the one that earns its keep.** If `polling_interval` in
`cable.yml` is written unquoted, the Solid Cable listener thread dies on its
first loop and the adapter never recreates it — no broadcast reaches any
subscriber for the life of the process, and nothing is logged. See
`broadcasts-and-streams.md` § "the `polling_interval` YAML footgun".

Reproducing that failure shows why the other three numbers don't help. The
listener is dead, but broadcasts still get written to `solid_cable_messages`
normally, so table volume looks healthy. Connection count is unchanged —
clients are still attached, just receiving nothing. Action duration says
nothing, because the actions aren't the problem. A ping that stops arriving is
the only one of the four that catches it.

Client round-trip time (the browser's own latency) is deliberately left out.
It needs custom ping-response handling in the JavaScript, and it is the least
likely of the four to be the cause of anything.

## Why not Prometheus and Grafana

The standard answer for this is Yabeda feeding Prometheus feeding Grafana, and
for a large app that wants histograms and percentiles it is the right one — see
`rails-stack/references/gem-shortlist.md` for the escalation. It is a poor
trade for a project on one Hetzner box, because it means running two more
services to get charts.

The measurements themselves don't need any of it. Delivery lag is a
subtraction, connection count is an array length, and Better Stack is already
receiving this app's logs.

## Piece 1: action duration

Always safe to run — subscribing to a notification costs nothing while the
event never fires.

```ruby
# config/initializers/cable_monitoring.rb
ActiveSupport::Notifications.subscribe("perform_action.action_cable") do |event|
  Rails.logger.info("cable.action",
    channel:     event.payload[:channel_class],
    action:      event.payload[:action],
    duration_ms: event.duration.round(2))
end
```

**Log the action name, not the payload.** The notification's payload also
carries `data:`, the raw message the client sent. Logging it ships user content
to Better Stack.

Sentry is already timing these actions — it wraps every channel action in a
transaction whether or not this piece is installed (see `rails-stack`'s
`references/gems.md` § sentry-rails). What this adds is a log line per action,
at full rate, in the place the alerts live: Sentry's copy is sampled, and lands
in an error tracker rather than somewhere you can threshold on duration.

## Piece 2: delivery lag and connection count

A recurring job broadcasts a message carrying the current time. Every web
process is subscribed, receives it, and logs how late it arrived — along with
how many clients that process is holding.

This measures the real production path end to end: a background worker writes
the broadcast, and a web process delivers it. That is the same route a Turbo
Stream takes.

**The job** — runs in the Solid Queue worker:

```ruby
# app/jobs/cable_monitor_job.rb
class CableMonitorJob < ApplicationJob
  def perform
    ActionCable.server.broadcast("cable_monitor", { sent_at: Time.current.to_f })
  end
end
```

Under the `production:` block of `config/recurring.yml`:

```yaml
  cable_monitor:
    class: CableMonitorJob
    schedule: every minute
```

**The subscriber** — add to the same initializer, at the bottom:

```ruby
if ENV["CABLE_MONITORING"].present?
  ActionCable.server.pubsub.subscribe("cable_monitor", ->(raw) {
    sent_at = JSON.parse(raw).fetch("sent_at")
    Rails.logger.info("cable.delivery",
      lag_ms:      ((Time.current.to_f - sent_at) * 1000).round(1),
      connections: ActionCable.server.connections.length)
  })
end
```

**The env var guard is load-bearing.** `pubsub.subscribe` starts the Solid Cable
adapter's listener thread, which then polls Postgres for the life of the
process. Web processes need that thread anyway; `rails runner`, rake tasks, and
the job worker do not. Set `CABLE_MONITORING=1` on the web role only, in
`config/deploy.yml`.

Two details worth knowing:

- **`connections` is per-process.** Each web process logs its own count.
  Semantic Logger already stamps every line with `pid` and `host`, so sum
  across them in Better Stack — which also shows you one process holding all
  the connections, if that is what is happening.
- **Subscribe before broadcasting.** Solid Cable records the current message id
  when a channel is subscribed and only delivers ids above it, so a broadcast
  sent before any process subscribed is never seen. Boot-time subscription and
  a once-a-minute job satisfy this without any special care.

Because each process subscribes exactly once, it receives exactly one callback
per ping, so no locking is needed around the measurement.

## What to alert on

**Absence, first.** A dead listener produces silence, not a large number — the
lag never gets logged because the message never arrives. Alert on *no*
`cable.delivery` line in five minutes. This is the alert that would have caught
the `polling_interval` failure.

Then, in rough order of usefulness:

- `lag_ms`, with a threshold derived from your own `cable.yml` — **do not
  copy a number out of this file.** A broadcast waits for the next poll, so
  expected lag runs from near zero up to the full `polling_interval`,
  averaging about half of it, plus query time. The gem's default is
  `0.1.seconds`, and on that setting pings measured 50–110 ms on an idle
  local Postgres. **The ceiling moves with the setting**: at `"0.5.seconds"`,
  half a second of lag is healthy, and an alert at "a few hundred
  milliseconds" would fire constantly. Read the configured value first.
- `connections` dropping sharply, or collapsing onto one process.
- `duration_ms` on `cable.action` climbing — a slow channel action blocks the
  thread handling it, and past a few seconds that costs you connections. See
  below.

### A stalled process disconnects every browser, silently

This is the failure with no error attached, and it is worth knowing the two
numbers that produce it. Both are Action Cable defaults, read from the gem
(8.1.3.1):

- The server pings every open connection every **3 seconds**
  (`BEAT_INTERVAL`, `lib/action_cable/server/connections.rb:14`).
- The browser declares the connection stale and reconnects after **6 seconds**
  without a ping (`ConnectionMonitor.staleThreshold`,
  `app/assets/javascripts/action_cable.js:110`).

So a process that stalls for more than about six seconds drops every client
attached to it. Nothing raises, nothing returns 5xx, and nothing is logged —
the browsers simply reconnect, and the only trace is `connections` dipping and
recovering. If users report being "randomly disconnected" and no error tracker
shows anything, this is the mechanism to suspect.

The beat is posted to the **event loop**, not to the worker pool
(`connections.rb:33-36`). So saturating the worker pool — 4 threads by default,
`server/configuration.rb:26` — does not block the timer directly; it delays
beats by competing for Ruby's global lock with the single event-loop thread
that performs every socket write. (That last step is read from the source, not
measured.)

**A slow database does not cause this.** It is worth separating the two,
because they look similar from the outside and want different fixes. If
Postgres is slow, the Solid Cable listener falls behind, broadcasts arrive late
and the page goes stale — but connections hold, because the heartbeat never
touches Postgres. Stale UI with a steady `connections` count is a delivery
problem; browsers dropping and reconnecting is a stalled process.

One consequence for anyone tempted to raise `BEAT_INTERVAL`: besides walking
into that 6-second browser threshold, it also walks toward the idle-connection
timeout applied by whatever proxies the WebSocket. Cloudflare's is around 100
seconds on its Free and Pro plans, so the 3-second default is nowhere near it
(read from a summary of Cloudflare's WebSockets documentation on 2026-09-12,
not the page itself — check there, it is authoritative). There is no reason to
raise it.

### Lag is a setting before it is a symptom

If `lag_ms` sits just under the configured `polling_interval` and never
varies, nothing is wrong — that is the poll cycle, and the only way to lower
it is to poll more often. Treat a lag figure that tracks the setting as the
price of the setting.

Raising the interval is worth less than it looks. It does not reduce Neon
compute costs — those are billed by how long the compute stays awake, and a
listener polling every few seconds keeps it awake just as thoroughly as one
polling ten times a second (see `docs/PROJECT_ADR.md` § "The free tier does
not cover an always-on site"). What it does buy is fewer queries;
what it costs is delay the user sees, between the broadcast and the DOM
changing. That is a worse trade than the same change on Solid Queue, where a
late job is invisible.

## Broadcast volume, without any new code

Solid Cable writes every broadcast to `solid_cable_messages`, so PgHero can
show you the traffic. Read the number correctly:

```sql
SELECT count(*) FROM solid_cable_messages
WHERE created_at > now() - interval '1 minute';
```

With the default `message_retention` of one day, that table holds *every*
message from the last 24 hours, not a backlog of undelivered ones. **Total row
count is throughput, not lag** — a large table means a busy app, not a stuck
one. Rows in the last minute is the broadcast rate.

**This is not a health check.** Rows are written by the broadcasting process
and read by a separate listener thread, so the table fills at its normal rate
while delivery is completely broken. Use it to see how much traffic there is,
never to conclude that traffic is arriving.

## Trimming on a schedule: `autotrim: false`

Solid Cable deletes messages older than `message_retention` with
`SolidCable::TrimJob`. By default it runs that job inline after every
broadcast. The job returns at once on about 98% of those calls, but Active Job
logs a `Performing` and a `Performed` line for every one, so an app that
broadcasts a few hundred times an hour writes twice that many log lines doing
nothing. In this app that was half its production log (2026-11-23).

This project turns it off and runs the job on a schedule instead. In the
`production:` section of `config/cable.yml`:

```yaml
  autotrim: false
  trim_batch_size: 1000
```

and in the `production:` section of `config/recurring.yml`:

```yaml
  trim_cable_messages:
    class: SolidCable::TrimJob
    schedule: every 10 minutes
```

With `autotrim: false`, every run trims, deleting up to `trim_batch_size`
expired rows: 6,000 an hour at these numbers. If the app broadcasts more than
that, raise `trim_batch_size` or run the job more often, or the table grows
without limit. The
broadcast-rate query above, multiplied by 60, is the hourly figure to compare.
(solid_cable 4.0.2, `lib/solid_cable.rb` and `app/jobs/solid_cable/trim_job.rb`.)

`spec/config/cable_spec.rb` checks all three settings (`references/cable_trim_spec.rb`
is the template copy). It has to replace `SolidCable`'s config with
the production section minus `connects_to`: the test environment never loads
that section, and `connects_to` names a database the test environment doesn't
have.

Trimming won't show up as load either way.

## Verification status

Checked against the gems in this lockfile (Rails 8.1.3, solid_cable 4.0.0),
on a throwaway database that was dropped afterwards:

- `perform_action.action_cable` carries `channel_class`, `action`, and `data`,
  and `event.duration` is a Float in milliseconds.
- Semantic Logger's two-argument form reaches the appender, nesting the fields
  under `payload` and stamping `pid` and `host` automatically.
- `pubsub.subscribe` plus `ActionCable.server.broadcast` round-trips on the
  Solid Cable adapter, delivering a JSON string to the callback.
- With `polling_interval` set to a Float, the listener thread dies on its first
  loop, broadcasts continue to be written to `solid_cable_messages`, and
  nothing is ever delivered.

Read out of actioncable 8.1.3.1 on 2026-09-12, for § "A stalled process
disconnects every browser": `BEAT_INTERVAL = 3` and the heartbeat posted to the
event loop (`lib/action_cable/server/connections.rb:14` and `:33-36`),
`ConnectionMonitor.staleThreshold = 6`
(`app/assets/javascripts/action_cable.js:110`), and `@worker_pool_size = 4`
(`lib/action_cable/server/configuration.rb:26`). The account of *how* a busy
worker pool delays the beat is reasoning from that source rather than a
measurement, and is marked as such in the text.
