# Specs that touch external APIs

WebMock blocks real HTTP from specs by default (`WebMock.disable_net_connect!(allow_localhost: true)`). For external-API code paths you have three options:

- **Stub at the boundary** (WebMock `stub_request` or `allow(Client).to receive(...)`). Best for cheap, deterministic shapes — auth failures, malformed responses, rate-limit errors. Used for the unhappy paths of any external-API code.
- **Record once with VCR** (cassette files committed). Best for happy-path round trips where the real provider response shape is the assertion target.
- **Hit live** (rare, dev-only). For one-off exploration before deciding on a stub shape.

Default: stub. Reach for VCR when the response shape is rich enough that hand-rolling a stub would be brittle and re-recording occasionally is cheaper than maintaining a fake.

## WebMock gotchas

### Stub specificity beats LIFO registration order

WebMock's "last registered stub wins" rule only holds *between stubs of equal specificity*. A stub with `with(query: hash_including(...))` (or any `with` constraint) is more specific than a plain `stub_request(:get, url)` and matches first, regardless of which was registered later.

This bites when a `before` block sets up a constrained happy-path stub and an example then registers a *plain* error-case stub expecting to override it:

```ruby
before do
  stub_request(:get, described_class::URL)
    .with(query: hash_including("order" => "created_at DESC"))
    .to_return(status: 200, body: JSON.generate(records))
end

it "raises on a non-200 response" do
  # Intended to override — but the more-specific before stub still matches first
  stub_request(:get, described_class::URL).to_return(status: 500, body: "")
  expect { described_class.call }.to raise_error(...)   # FAILS — gets 200
end
```

**Fix:** give the override the same constraint as the `before` stub so they're equal-specificity and LIFO applies:

```ruby
stub_request(:get, described_class::URL)
  .with(query: hash_including("order" => "created_at DESC"))
  .to_return(status: 500, body: "")
```

### `WebMock::NetConnectNotAllowedError` inherits `Exception`, not `StandardError`

When WebMock blocks a real HTTP call it raises `WebMock::NetConnectNotAllowedError`, which descends from `Exception` — so a `rescue StandardError` (in production code or test setup) **will not catch it**.

This surfaces most in system specs: a browser-driven request goes through the full stack, hits a service object that makes an HTTP call (e.g. reading from R2), WebMock blocks it, and the error sails past any `rescue StandardError` in the controller. The spec fails with a cryptic 500 instead of the expected page.

**Fix (preferred):** stub the service at its boundary for the spec types that exercise the path, so no HTTP call happens:

```ruby
config.before(:each, type: :system) do
  allow(MyService).to receive(:read_or_empty).and_return({})
end
```

**Fix (only if the controller genuinely fails open on network errors):** rescue `Exception`, and say why:

```ruby
rescue Exception => e  # rubocop:disable Lint/RescueException
  # WebMock::NetConnectNotAllowedError (< Exception) only reachable in test;
  # production hits this path on real network errors.
  Rails.logger.warn("External service unavailable: #{e.message}")
  false
end
```

Prefer the boundary stub — `rescue Exception` in app code is a smell you're only paying for the test environment.

## VCR setup for LLM / external API specs

VCR isn't in this project's Gemfile, because the app calls no LLM. If it ever does, this config has been load-tested against Anthropic via Cloudflare AI Gateway; put it in its own file under `spec/support/`:

```ruby
require "vcr"

VCR.configure do |c|
  c.cassette_library_dir   = "spec/cassettes"
  c.hook_into              :webmock
  c.configure_rspec_metadata!
  c.default_cassette_options = {
    record:               :once,           # record on first run; play back on subsequent
    re_record_interval:   30.days,         # nudge if cassettes get stale
    match_requests_on:    [:method, :uri, :body]
  }
  c.filter_sensitive_data("<API_KEY>")          { ENV["ANTHROPIC_API_KEY"] }
  c.filter_sensitive_data("<CF_AIG_TOKEN>")     { ENV["CF_AIG_TOKEN"] }
end
```

In specs, tag examples with `:vcr` (or wrap with `VCR.use_cassette`):

```ruby
it "imagines a record via Claude", :vcr do
  # cassette filename derived from example description
end
```

### Make LLM responses byte-stable enough to cassette-match

`match_requests_on: [:method, :uri, :body]` matches on the literal request bytes. LLM clients send temperature/sampling settings in the body — non-zero temperature produces a different response on every re-record. Pin `temperature: 0` in tests:

```ruby
RSpec.configure do |c|
  c.before(:each, :vcr) do
    allow(MyAiClient).to receive(:default_temperature).and_return(0)
  end
end
```

Temperature 0 isn't perfectly deterministic across model versions, but it's stable enough that byte-matching on request body works in practice. When a model version changes, cassettes will mismatch — re-record.

### Re-record workflow

Document this somewhere visible (`spec/cassettes/README.md` or a comment at the top of `vcr.rb`):

> To re-record cassettes against the live API, set `ANTHROPIC_API_KEY` (or whichever provider's key) in `.env`, delete the cassette files you want to refresh, and re-run the suite. CI plays back; failing cassette lookups on CI are loud (not silent re-records).

A rake task makes this less error-prone:

```ruby
# lib/tasks/vcr.rake
namespace :vcr do
  desc "Delete all cassettes and re-run the suite against the live API"
  task :re_record do
    FileUtils.rm_rf("spec/cassettes")
    sh "bundle exec rspec"
  end
end
```

### Cassettes that depend on stable response ordering

If your spec asserts on a list returned from Claude (or any LLM) — e.g. "the second record's `name` field" — the response order is influenced by the prompt order. When the gem / app changes how records are batched into the prompt, cassettes that asserted on positions will silently start failing. Prefer asserting on identity (`expect(returned).to include(an_object_with_name: "Sera"))`) over position whenever the assertion permits it.

## Deterministic ordering for `ORDER BY RANDOM()` queries

If your code uses `ORDER BY RANDOM()` (e.g. for sampling few-shot examples, picking a random feature row), the resulting list isn't reproducible from Ruby and can't be cassette-matched. Postgres `RANDOM()` isn't seedable from the client side.

The cleanest fix is a config flag the gem/app honours, swapping `RANDOM()` for `id` (or any other stable column) when set:

```ruby
# Production code
order_clause = if Rails.application.config.deterministic_random_order
                 "id"
               else
                 "RANDOM()"
               end
scope.order(Arel.sql(order_clause))
```

```ruby
# spec_helper.rb
Rails.application.config.deterministic_random_order = true
```

Unit-test the flag itself by regex'ing `.to_sql` against both branches:

```ruby
it "uses RANDOM() in production mode" do
  Rails.application.config.deterministic_random_order = false
  expect(MyModel.shuffled.to_sql).to match(/RANDOM\(\)/i)
end

it "uses id when deterministic mode is on" do
  Rails.application.config.deterministic_random_order = true
  expect(MyModel.shuffled.to_sql).not_to match(/RANDOM\(\)/i)
end
```

Don't hash-derive a pseudo-random seed in test mode — it's more destructive than helpful (subtle differences from production behaviour that mask real bugs). Just swap to a stable column.
