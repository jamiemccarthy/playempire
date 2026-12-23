# What fills the production log

For when the log service's monthly allowance is running out, or to check what
a change did to log volume. BetterStack's free tier was 1 GB a month, kept 3
days of logs, and stopped taking logs once the allowance was spent (as of
2026-11-23; BetterStack's pricing page is authoritative). So BetterStack can't
say what used up the allowance. Measure on the VM instead, where Docker keeps
the container's own log.

## Measuring an hour

```sh
ssh root@"$(cat .kamal/host)" 'docker logs --since 1h $(docker ps -q -f label=service=playempire -f label=role=web | head -1) 2>&1' \
  | ruby .claude/skills/deploy-and-verify/references/log_summary.rb
```

The host and service name are `servers.web` and `service` in
`config/deploy.yml`. The script
(`references/log_summary.rb`) groups lines by level, logger name and the first
60 characters of the message, with numbers and hex IDs masked, and prints each
group's line count, bytes and average size, largest first. A job's lines are
grouped by job class, since its job ID is cut off. Only those message prefixes
reach the terminal, never whole lines.

Count lines as well as bytes. The Vector agent that ships the log adds the
container's Docker labels, about 400 characters, to every line it sends, so a
short line costs nearly as much as a long one. Measure an idle hour as well as
a busy one: what fills the log when nobody is using the site is what runs out
the allowance.

## Sources already known, and where each is handled

| Line | Source | Handled in |
|---|---|---|
| `"msg":"Request"`, beside Rails' `Completed` line for the same request | Thruster's request log | `THRUSTER_LOG_REQUESTS: false` in `config/deploy.yml`; `rails-stack` skill, `references/configuration.md` § Log volume |
| `Performing` / `Performed SolidCable::TrimJob`, two per broadcast | Solid Cable's `autotrim` | `rails-turbo` skill, `references/cable-monitoring.md` § Trimming on a schedule |
| `Enqueued` / `Performing` / `Performed` for a job in `config/recurring.yml` | Active Job's routine lines | `config/initializers/scheduled_job_logging.rb`; `rails-stack` skill, `references/configuration.md` § Log volume |
| `Completed #create` from `SeenController`, one a minute per open play page, and `Completed #show` from `TranscriptsController`, one per reconnect | The play page's own requests | `config/initializers/routine_request_logging.rb`, which leaves out the successful ones |
| `[ahoy] Visit excluded` or `Request excluded` | Ahoy on a controller only other programs call | `skip_before_action :track_ahoy_visit` in the `Internal::` controllers and `Health::JobsController`; `rails-stack` skill, `references/gems.md`, the ahoy_matey entry |
| kamal-proxy's request lines | kamal-proxy | Dropped in Vector by the Kamal hook `.kamal/hooks/post-deploy` |
| Not a log line: OpenTelemetry spans from Solid Queue's polling, which BetterStack bills per span | BetterStack OTel | Not enabled in this project (CLAUDE.md § Third-Party Services, BetterStack) |

Anything else at the top of the summary is the app's own. A line the app writes
on every request or every job run usually belongs at debug.
