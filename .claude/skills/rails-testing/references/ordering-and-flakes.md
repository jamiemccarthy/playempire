# Ordering-dependent failures and flake methodology

When `rake rspec:claude` returns a failure, the seed is captured in the log filename. Use this workflow before chasing the failure itself.

## Methodology

1. **Reproduce:** re-run with the same seed: `ARGS="--seed XXXXX"`.
   - If it passes, the failure is **non-deterministic** (browser state flake or timing) rather than a pure state-pollution ordering dependency. Skip to step 5.
   - If it fails the same way, continue.

2. **Check isolation:** run only the failing spec(s): `ARGS="spec/path/to_spec.rb:LINE"`.
   - If it passes in isolation, something earlier in the suite is polluting state. Continue to step 3.
   - If it fails in isolation, the spec itself is broken (or stale data). Fix it without worrying about ordering.

3. **Bisect for true ordering dependencies:**
   ```bash
   bundle exec rspec --seed XXXXX --bisect
   ```
   Bisect runs many sub-passes to find the minimum set of specs that must precede the failing one for it to fail. Only works for deterministic ordering failures where a specific preceding spec always causes the problem. **Bisect doesn't work through `rake rspec:claude`** — the rake task holds the flock lock for its rspec run and bisect's child processes can't acquire it. Use bare `rspec` for bisecting.

4. **Check common culprits when bisect points at a spec:**
   - `stub_const` without cleanup
   - Class attribute set globally and not reset in an `after`
   - `ActiveJob::TestHelper` queue state
   - `Rails.application.config.x.*` set in an around-hook that crashed before the `ensure` reset
   - Seeded DB data left from a `rails db:seed` run against the test DB (see below)
   - Flipper flags enabled in one spec and not disabled
   - Cached class loaders / module constants
   - A bare constant assigned inside a `describe` block (see below)

5. **Browser flakes (non-deterministic):** gather multiple failing seeds, look at the failure message.
   - Identical message across different seeds + different failing specs = **browser-state accumulation problem**, not a Ruby-level state leak. Fix is `robust_fill_in` / `js_click` / `page.execute_script` on the affected interactions, not a data-cleanup hook. See `rails-turbo/references/system-specs.md` (Problems A–E).
   - Different messages across seeds = unrelated flakes; treat each individually.

## Convergence traps

- **Same seed run 3–5 times**: failing on one run and passing on the next indicates probabilistic browser flake, not deterministic ordering. Run the same seed multiple times before concluding.
- **"It passed in isolation, it must be pollution"**: not always — system specs can also fail when the Chrome session is freshly started vs. mid-suite. Try running the failing file with a few other random files preceding it before assuming pollution.

## Seeded DB pollution in the test database

If `rails db:seed` was ever run against the test DB, those seed rows persist across spec runs (transactional fixtures only roll back rows created *during* an example). This causes ordering failures for specs that assert exact counts: `expect(page).to have_css(".card", count: 4)` fails when N seeded records are already present alongside the 4 the spec creates via `let!`.

**Detection:** spec passes in isolation (fresh FactoryBot data only) but fails in the full suite, or fails in any run where `db:seed` was ever run against the test DB.

**Fix:** purge or neutralize the seeded data in a `before` block. Use `update_all(featured: false)` rather than `destroy_all` — `destroy_all` will fail with a FK violation if other records reference the seeds. `update_all` sidesteps the FK by not removing the rows.

```ruby
before do
  # let! widgets already exist (let! runs before this block);
  # exclude them so we only neutralize seeded extras.
  test_ids = [widget_a.id, widget_b.id, widget_c.id, widget_d.id]
  Widget.where(featured: true).where.not(id: test_ids).update_all(featured: false)
end
```

**`let!` ordering note:** `let!` is implemented as a `before` hook that fires in the order the `let!` declarations appear in the file. A `before` block defined *after* the `let!` declarations therefore runs *after* the `let!` records exist. This is why the cleanup block above can reference `widget_a.id` etc.

## A bare constant in a `describe` block is assigned to `Object`

`ROUTES = { ... }` written directly inside `RSpec.describe SomeClass do ... end` looks scoped to that example group. It is not. Ruby decides where a constant assignment lands **lexically** — from the `class` or `module` keywords that textually enclose it in the source — not from `self`. `describe` runs its block through `class_exec`, which changes `self` but adds no lexical nesting, so a constant assigned at the top level of a spec file goes to `Object`, the one constant table every spec file shares.

**Symptom:** two spec files assign the same constant name this way — typically a small lookup table copied from one file to seed another. Each passes alone. Run together, the file loaded *last* wins, and the other file's lookups silently read another spec's data, failing with a `KeyError` or a wrong value that reads like ordinary fixture drift.

It is the **load** order that decides this, not the example order, so `--order random` and a fresh seed change nothing: the same file loses every run. If both files happen to assign the same value, nothing fails at all and the leak sits there until one of them changes.

**Detection:** Ruby warns, naming both sides:

```
b_spec.rb:2: warning: already initialized constant ROUTES
a_spec.rb:2: warning: previous definition of ROUTES was here
```

That goes to stderr at load time, which `rake rspec:claude` merges into its log, so grep the run log rather than the terminal:

```bash
grep -n "already initialized constant" tmp/rspec_claude_runs/<the run>.txt
```

`--bisect` can find this one — in a two-file reproduction it reported the failure as order-dependent and named both files. It just cannot say why, and the file it hands you looks unconnected to the failure. The warning is the faster route.

**Fix:** don't assign a bare constant inside a `describe` block. A method is scoped to the example group and carries no lexical surprise:

```ruby
# assigns Object::ROUTES — visible to every other spec file
RSpec.describe Foo do
  ROUTES = { "a" => "b" }.freeze
end

# scoped to this example group
RSpec.describe Foo do
  def routes
    { "a" => "b" }
  end
end
```

Behaviour above reproduced against RSpec 3.13 and Ruby 4.0 in 2026-08.

## Long-session Chrome degradation

A separate family of flakes hits late in long full-suite runs — Chrome's internal event-dispatch state accumulates after hundreds of examples and clicks/keystrokes start silently dropping. See `rails-turbo/references/system-specs.md` for the full taxonomy (Problems A/B/C) and the mitigation ladder (`js_click_button`, `robust_fill_in`, `page.driver.quit` in heavy files, `Capybara.reset_session!` for scroll-heavy files).
