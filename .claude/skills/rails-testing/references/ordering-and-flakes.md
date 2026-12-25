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

   **When no small set of specs causes it.** Bisect assumes some earlier spec *does* something to the failing one. Sometimes none does. The sign: the full set of preceding specs makes it fail, but each half passes, each three-quarters passes, and even the first and last eighths together pass. The failure depends on *how many* specs ran, not *which*. Look for whatever grows with every spec run:

   - FactoryBot sequences (`sequence(:email_address) { |n| "userajqvxmcroxvu#{n}@example.com" }`): the failing spec gets a different `n` in every order
   - database ids, when the test database isn't reset between runs
   - the clock: elapsed time, or a date boundary crossed mid-run
   - random values drawn from a shared seed
   - the size of an in-process cache or pool

   Print the value the failing spec actually got (the email, the id, the time), then try that exact value in a spec run on its own. In one project the failing spec signed in as `user321@example.com`; that email/password pair was in Google's breach list, and Chrome reacted to it (`rails-turbo` skill, `references/system-specs.md` § "Clicks and keystrokes silently ignored"). The 810 earlier specs mattered only because they moved the sequence to 321.

   A bisect can run for over an hour with no visible output and still not converge on a failure like this. A faster loop: save the failing order (`--format json --out order.json` lists each example's id in the order it ran), write a short script that reruns chosen slices of it with bare `rspec` in the same order, and experiment with that. One slice run took about 50 seconds.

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
   - A click, `fill_in` or keypress that silently does nothing, or a `sign_in_with_form` that stays on the sign-in page, in one example per run and a different one under each seed: check first that the Capybara Chrome driver turns off `password_manager_leak_detection`. The failing example may be the one *after* the example that signed in with the flagged credentials. See `rails-turbo/references/system-specs.md` § "Clicks and keystrokes silently ignored", which also has a diagnostic for whether input reached the page and a way to log which credentials each example used. If the preference is already set, read the `sign_in_with_form` failure message (`rails-turbo/references/system-specs.md` § "Reading a `sign_in_with_form` failure"), which records how far the click got.
   - A click or fill inside a `<turbo-frame>` that loads from `src`, ignored now and then, more often on a slow or busy machine and less often when run alone: the spec acted before the frame's `turbo:frame-load`, and a handler for that event undid it. Wait for `turbo-frame#id[complete]` (`rails-turbo/references/system-specs.md` § Sync points).
   - Different messages across seeds = unrelated flakes; treat each individually.

## Convergence traps

- **Same seed run 3–5 times**: failing on one run and passing on the next indicates probabilistic browser flake, not deterministic ordering. Run the same seed multiple times before concluding.
- **"It passed in isolation, it must be pollution"**: not always — system specs can also fail when the Chrome session is freshly started vs. mid-suite. Try running the failing file with a few other random files preceding it before assuming pollution.
- **"The inputs are identical in passing and failing runs."** Check *which* inputs were compared. In one investigation the page HTML was byte-identical in passing and failing runs, which was taken to mean the cause had to be outside the app. The HTML was identical, but the *data the test typed into it* (the email) was not. Before accepting "nothing differs", list everything that flows into the failing step — what the server sends, what the test sends, the environment, the time — and confirm each one was compared.
- **An error that appears in the log right when things go wrong** may be an effect of the cause rather than the cause. In one investigation Chrome logged a macOS display error about 100ms before input stopped arriving, and a whole theory was built on it; the error was Chrome creating the window for the invisible dialog that was the real cause. Check whether the same line also appears in passing runs (there it appeared 18 times in a passing run), and treat a coincident line as a timing marker until an experiment shows it causes anything.

## Finding where something goes missing

Order and seed experiments answer *when* a spec fails. They don't say *where* the work goes missing. When something silently fails to happen — a keypress never arrives, a job never runs, an email never sends, a broadcast never renders — trace it along its path and find the **last point that saw it**.

- **Instrument the layer where it vanishes, not the layer where you noticed.** Logging at the page ("no keydown arrived") only confirms the symptom. Logging in the middle of the path — did the browser receive it, did it hand it on — shows where it stopped. For a third-party component, use its own tracing or verbose logging. For Chrome, collect a trace through chromedriver's performance log:

  ```ruby
  options.logging_prefs = { performance: "ALL" }
  options.perf_logging_prefs = { traceCategories: "input,latencyInfo" }
  # ... after the failing step:
  page.driver.browser.logs.get(:performance)
  ```

  Those are the Ruby option names in selenium-webdriver 4.49.0 (as of 2026-10-04); passing `perfLoggingPrefs` through `add_option` raises "not w3c compliant". Elsewhere the equivalents are Active Job and Solid Queue logs, Action Mailer delivery logs, and Postgres statement logging.
- **Read the third-party source at the exact version you run.** Once a trace names the function where the work stops, read that function at the matching release tag, not from memory or general docs. For a gem, `bundle open <gem>`.
- **Choose experiments that split the possibilities in two.** Prefer an experiment whose result rules out a whole family of explanations over one that tests a single favourite theory. In the keypress investigation, each of these took under a minute and ruled out a family:
  - text sent through a different internal route (Chrome's IME path) arrived, so the connection from browser to page worked
  - a new tab worked, so the problem was tied to the one tab
  - navigating to a different site cured it and navigating within the same site didn't, which pointed at something Chrome keeps per site

  Before running an experiment, write down what each possible result would rule out. If every result leaves the same theories standing, pick a different experiment.
- **A code path that would produce the symptom is a candidate, not the answer.** Reading source, it is easy to find *a* path that fits and stop there. Confirm it with an experiment that would fail if the candidate were wrong. In the keypress investigation two plausible code paths were found and turned out wrong before the third was confirmed by turning off a single Chrome preference.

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

## Clicks and keystrokes that silently drop

A system spec whose click, typing or keypress silently does nothing — in one test order, at any point in the run, even in the first example — may be Chrome's invisible breached-password dialog after a sign-in with common test credentials. Rule that out first; the fix is one preference in the Capybara Chrome driver. See `rails-turbo/references/system-specs.md` § "Clicks and keystrokes silently ignored", and its next section for the JavaScript stand-ins to use only if input still drops with the preference set.
