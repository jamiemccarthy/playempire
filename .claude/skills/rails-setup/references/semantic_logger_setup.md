# rails_semantic_logger setup

This is multi-file and trips people up. There are three places to touch:
`application.rb`, `development.rb`, and a new initializer.

## 1. `config/application.rb`

Inside `class Application < Rails::Application`:

```ruby
config.semantic_logger.application = "myapp"
config.semantic_logger.environment = Rails.env
config.rails_semantic_logger.appenders do |appenders|
  if Rails.env.local?
    appenders.add_server(io: $stdout, formatter: :color)
  else
    appenders.add(io: $stdout, formatter: :json)
  end
end
```

This is the rails_semantic_logger 5.0 appenders API. Declaring **any**
appender in the block replaces the default log-file appender, so no
separate `add_file_appender = false` flag is needed (the old
`add_file_appender=` and `console_logger=` setters are deprecated).

The `Appenders` methods name the *context* in which the appender is
created:

- `add` — created in **every** context (server, rake, runner, console,
  job worker).
- `add_server` — created only while **serving requests** (`rails
  server`/rack). Defaults to `$stdout`, formatter `:color`.
- `add_console` — created only inside a `rails console`.

So **prod → `add(json)`** ships JSON to stdout in every context (Solid
Queue jobs and rake tasks included → Vector → BetterStack). **Dev/test →
`add_server(color)`** gives a color console only while serving; in
non-serving boots (rspec, rake) no appender is created, so **specs stay
quiet** and there's no `log/test.log`. Do **not** use `add` for the
dev/test branch — it would create the appender during rspec and spam
color logs into test output.

Verify after landing:

```bash
RAILS_ENV=test bin/rails runner 'p SemanticLogger.appenders.size'   # => 0
bundle exec rspec <any_spec> 2>&1 | grep -c "add_file_appender"     # => 0
```

## 2. `config/environments/development.rb`

```ruby
config.rails_semantic_logger.semantic   = false
config.rails_semantic_logger.started    = true
config.rails_semantic_logger.processing = true
config.rails_semantic_logger.rendered   = false

# Same env var production reads. Stays :debug by default; set RAILS_LOG_LEVEL=info
# for long-running scripts, where per-query logging writes gigabytes to no purpose.
config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "debug")
```

These tune *which* Rails lifecycle events log and how verbosely. The
color console appender itself is declared once in `application.rb` (the
`add_server` branch above) — don't add another `add_appender` here or
dev output will double up.

`config.log_level` keeps the dev default at `:debug` — the point of the
line is that the override is spelled the same way in both environments
(`production.rb` already has `ENV.fetch("RAILS_LOG_LEVEL", "info")`), so
`RAILS_LOG_LEVEL` does something no matter which environment it's set in.

## 3. `config/environments/production.rb`

DELETE these two lines that ship with `rails new`:

```ruby
config.log_tags = [ :request_id ]
config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)
```

semantic_logger replaces them. Leaving them in doubles up the log stream.

Also tune backtrace allocation here — attach backtraces only at `:error` and
above, not `:warn` (they're expensive to allocate). Sentry still gets full
backtraces because it captures from the exception object directly, not from log
entries:

```ruby
config.semantic_logger.backtrace_level = :error
```

## 4. `config/initializers/semantic_logger.rb`

Copy `references/semantic_logger.rb` verbatim. It does two things:

1. Strips backtraces entirely from `ActionController::RoutingError` and
   `ActiveRecord::RecordNotFound` — these come from public-internet
   scanners and the backtrace is noise that fills up BetterStack.
2. Trims all other exception backtraces to the last 3 app-only lines
   (drops `/gems/` frames). Keeps logs readable.

The initializer uses the pattern
`replacement = log.exception.class.new(...)` instead of mutating the
exception in place. Frozen exceptions in newer Rubies raise FrozenError
on `set_backtrace(nil)` — replacement is the safe form.

## 5. `app/controllers/application_controller.rb`

Add `append_info_to_payload` to enrich the "Completed #action" log entry
with fields that the default `process_action` payload omits:

```ruby
def append_info_to_payload(payload)
  super
  payload[:remote_addr]         = request.remote_ip
  payload[:resp_content_type]   = response.content_type
  payload[:resp_content_length] = response.content_length
end
```

`request.remote_ip` reflects the real client IP after any IP-rewriting
middleware (e.g. `CloudflareRealIp`) has run. `response.content_length`
is `nil` for streaming/chunked responses; semantic_logger omits nil fields
so no special handling is needed.

## Quieting a long-running script or rake task

Development logs every query at `:debug`, and `config.active_record.verbose_query_logs
= true` attaches a backtrace to each one. Across a multi-hour batch job that's
gigabytes of writes nobody will read — slow, and it spends SSD write endurance.

Put this at the top of any `bin/rails runner` script or rake task that does bulk work:

```ruby
SemanticLogger.default_level = (ENV["RAILS_LOG_LEVEL"].presence || "info").downcase.to_sym if defined?(SemanticLogger)
```

`SemanticLogger.default_level` is the switch that works. **`ActiveRecord::Base.logger
= nil` is not** — `rails_semantic_logger` routes query logging through its own
appenders, so nilling that logger leaves the output exactly as it was and the script
only looks quieted.

Default the script to `info` rather than inheriting dev's `:debug`. Batch jobs don't
need per-query logs, and the operator can pass `RAILS_LOG_LEVEL=debug` when something
needs diagnosing. The `if defined?(SemanticLogger)` guard keeps the line safe in an app
that hasn't adopted the gem — these scripts get copied between projects.
