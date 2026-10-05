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

## A failing system spec and its screenshot

When a system spec fails, Rails saves a screenshot and the log prints its path
as `[Screenshot Image]: <path>.png`.

**Only an Anthropic model that accepts images (Sonnet, Opus, Fable) may Read
that file.** Many other providers reject image input, and a rejected image can
leave the session unable to accept any further commands, so the whole session
is lost. If you are not certain you are such a model, don't read it. Diagnose
from the failure text and the page's HTML instead: add
`File.write("tmp/failure.html", page.html)` just before the failing line, or
use `puts page.html`, and grep for the selector the assertion wanted.

The same rule applies to screenshots taken of the running dev app (the
`view-dev-app` skill).
