# Jobs and alerts in production

How Sentry groups alerts, and how Solid Queue's recurring and retrying jobs
behave outside a worker.

**Jobs aren't running, or the uptime monitor on `/up/jobs` is failing?** The
503 body only says `unhealthy`. To see which check failed, search Better Stack
for `/up/jobs:`, where each failed check is logged at error level. What each
check means, and the first console
queries for a jam, are in the `rails-stack` skill's
`references/configuration.md` § "Watching the queue from outside it".

## Sentry alert grouping: static message, variable detail in `extra`

Sentry groups issues by the **message string**. For a recurring or parametrized alert (a periodic health check, a per-record warning), interpolating the variable detail into the message makes **every distinct value a separate Sentry issue** — a spreading problem fragments into dozens of alerts. Use a **static** message and put the variable detail in `extra:`:

```ruby
# BAD — each feed/age becomes its own issue
Sentry.capture_message("Source-data stale: feed=nightly_prices age=25d", level: :error)

# GOOD — one grouped issue; the variable detail rides in extra
Sentry.capture_message("Source-data stale",
  level: :error, extra: { stale: stale, threshold_days: 15 })
```

Specs for these alerts should assert on `extra`, not a message regex — see the `rails-testing` skill's rspec-patterns reference.

## Solid Queue recurring jobs: cron strings, and computing the next run

`config/recurring.yml` `schedule:` accepts both natural-language (`every 15 minutes`) and a **raw cron string** via Fugit (`"7,22,37,52 * * * *"`). Use a cron string to **stagger** a new recurring job off the :00/:15/:30/:45 minutes that every-15-min jobs all land on, avoiding contention. Fugit also takes the nth weekday of the month: `"0 9 * * sun#1 UTC"` is the first Sunday at 09:00 (fugit, checked 2026-12-16).

**Recurring jobs aren't pre-scheduled.** If a job is enqueued on the fly by a recurring *dispatcher* (a recurring task that calls `SomeJob.perform_later` when it fires), there is **no row in `solid_queue_scheduled_executions`** ahead of time — it materializes at dispatch and runs almost immediately. What Solid Queue holds is the recurring *schedule* (`solid_queue_recurring_tasks`, loaded from `recurring.yml`). To compute when a dispatcher next fires:

- `SolidQueue::RecurringTask#next_time` returns only the **immediate** next tick and takes no argument — you can't iterate future ticks with it.
- To walk ticks, parse the cron with **Fugit** (already loaded by solid_queue) and iterate, in **UTC** so it matches how the supervisor evaluates the schedule on a UTC prod server (and is deterministic in tests):

```ruby
task   = SolidQueue::RecurringTask.find_by(key: "my_dispatcher")
cron   = Fugit.parse(task.schedule)              # Fugit::Cron
cursor = Time.current.utc
tick   = cron.next_time(cursor).to_t.utc         # next occurrence strictly after cursor
# advance cursor = tick + 1 for the one after
```

When the dispatcher has its own gate (e.g. "only fan out Wed–Fri 12–19 UTC + a daily baseline"), the raw next tick is usually a no-op — expose the gate as a class predicate (`self.enqueues_at?(now)`) and iterate ticks until one passes it; that's the *meaningful* next run. Bound the loop (a daily baseline guarantees a hit within ~24 h). Testing: create the row directly (only `key` + `schedule` are `NOT NULL`) and `travel_to` a UTC time.

### A weekly or daily slot in a local time zone

Work out each occurrence from its own date, not by adding `1.week` or `1.day` to
another occurrence:

```ruby
Time.find_zone!(tz).local(date.year, date.month, date.day, hour, minute)
```

02:00 doesn't exist on the day daylight saving time begins, so Rails gives 03:00,
and `- 1.week` carries that hour into the week before. Code that finds last
week's slot that way looks for 03:00 instead of 02:00. On one site, that made a
job decide the week's email hadn't gone out, and it sent two.

A spec needs a slot inside the skipped hour to catch it: 02:00 on the Sunday the
clocks go forward. The same spec at 09:00 passes either way.

## `retry_on` + `perform_now` swallows the exception (console / rake)

A job with `retry_on SomeError, wait:, attempts:` run via `perform_now` (a console loop, a rake task) does **not** raise on failure. `retry_on` installs a `rescue_from` that catches the error and calls `retry_job` → which `perform_later`s a retry — so `perform_now` returns "cleanly" and the error is swallowed into the queue (a worker must actually retry it). A console `SOURCES.each { Job.perform_now(s) }` loop won't blow up on a bad source; it silently enqueues a retry and moves on — check logs / the job's provenance rows, don't trust the loop to have surfaced the failure. (For the spec-side implications, see the `rails-testing` skill's rspec-patterns reference.)
