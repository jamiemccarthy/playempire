# Troubleshooting

## Brakeman: "is not the latest version"

`bin/brakeman` passes `--ensure-latest 7`, and the Gemfile sets `cooldown: 3` on rubygems. Behavior after a new brakeman release:

- 0–3 days old: older version runs; `bundle update --conservative brakeman` can't update (cooldown blocks). Run `bin/brakeman` and trust the output.
- 4–7 days old: older version still runs; update available if wanted.
- 7+ days old: brakeman errors out. Remedy: `bundle update --conservative brakeman`.

Don't relax `--ensure-latest` or the cooldown — both are deliberate supply-chain / security-bitrot defenses.

## Brakeman: baselining a verified false positive non-interactively

`brakeman -I` (interactive ignore) is unusable in an agent / non-interactive shell. To baseline a *verified* false positive, build `config/brakeman.ignore` by hand from the JSON report's fingerprint:

```bash
bin/brakeman -f json -q | ruby -rjson -e 'puts JSON.pretty_generate(JSON.parse(STDIN.read)["warnings"])'
```

Copy the warning's `fingerprint` (plus type/file/line for readability) into the ignore file, and **always add a `note` justifying why it's safe**:

```json
{
  "ignored_warnings": [
    { "warning_type": "SQL Injection", "fingerprint": "<from json>",
      "file": "app/models/...", "line": 49,
      "note": "column literals via connection.quote_column_name; no user input." }
  ],
  "brakeman_version": "<bin/brakeman --version>"
}
```

Brakeman auto-loads `config/brakeman.ignore` from the default path — re-run `bin/brakeman` and confirm `Security Warnings: 0` / `Ignored Warnings: 1`. Only baseline warnings you've actually verified safe; the `note` is the audit trail for the next reader. A canonical real false positive: `Arel.sql("#{x}, week_end DESC")` flagged as SQL injection when `x` is assembled only from hardcoded column names passed through `connection.quote_column_name`.

## `rake rspec:claude` can't bisect

`--bisect` doesn't work through the rake task. The task holds a flock lock for the duration of its rspec run (see `spec_helper.rb`); bisect's child processes each try to acquire the same lock and abort. For bisecting, run `bundle exec rspec --seed XXXXX --bisect` directly.

## A failing system spec and the screenshot

A failed system spec's log ends with `[Screenshot Image]: /tmp/capybara/.../failure.png`. Do not Read that PNG to diagnose **unless** you are sure you, the AI reading this, are a model that can process images. If you are an Anthropic model such as Sonnet or Opus, you may read the image. But many non-Anthropic models cannot see it, and a Read on an image can poison the session so nothing further is accepted. In that case, diagnose from the log text and the page's rendered HTML instead: dump `page.html`, or grep the DOM for the selector the assertion was looking for.
