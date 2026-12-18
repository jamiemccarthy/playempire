# Keeping the suite fast

The figures here come from one site whose suite had grown to 2,336 examples and
5 minutes 7 seconds (2026-12-10). Changing seven spec files, about 80 lines,
brought it to 1 minute 26 seconds.

## What makes a suite slow

**A few files, not the number of examples.** Six files took 200 of the 306
seconds. The fastest 1,300 examples took about 10 seconds together, and deleting
29 redundant ones made no difference that could be measured.

**It happens in a jump.** Two full runs two hours apart took 3:05 and 4:28, after
three examples were added. Nobody noticed for two weeks, because the runner
printed only `GREEN`. `rake rspec:claude` now prints the run time, and a `SLOWER`
line after such a jump. A spec is cheapest to fix in the minutes after it is
written.

**Most of the slow ones ran on production-sized input:**

| Spec | Used | Needed | Before | After |
|---|---|---|---|---|
| Colors an image | 900,000 pixels | An image 64 pixels wide | 68 s | 0.3 s |
| Stores a grid | 265,000 cells | A small corner of it | 51 s | 0.4 s |
| Loads a data file | All 17,000 rows | The first 50 | 43 s | 0.2 s |
| Compares two searches | 1,372 pairs of rows, one `create` each | The same rows with `insert_all!` | 10 s | 0.5 s |
| "Fires at 10 or more" | 99 rows | 12 | 4.3 s | 0.7 s |

## Making it faster

1. **Profile before changing anything.** Every `rake rspec:claude` log ends with
   the 10 slowest examples; `ARGS="--profile 20"` shows more. Look for what the
   top few have in common.
2. **Size the input to the assertion.** For anything per pixel or per cell, use
   the smallest grid that still has the case in it. Insert rows in bulk when the
   rows aren't what is being tested. A spec over a second that doesn't use a
   browser is worth a question.
3. **Ask what only the full size proved, and check that separately.** Shrinking
   one grid lost the proof that two real resolutions line up; two lines of
   arithmetic on the real constants brought it back. If something can't be kept,
   say so in the commit message.
4. **Time a fix before believing it.** One change that looked from the code as if
   it would save 1 to 3 seconds a file saved nothing over the whole suite.
   Identical runs vary by 10 seconds or more, so run each side twice.

Two things not to do:

- **Don't fail CI on run time.** The variation between runs would make it fail at
  random.
- **Don't chase the first browser spec.** Whichever one runs first includes about
  2 seconds of Chrome starting, and in random order it is a different one each
  time.

## Before deleting a spec as redundant

Break the code in the way the spec would catch, then run it and the spec that
supposedly covers the same thing:

| What fails | Do |
|---|---|
| Both | Delete it |
| Only the one you meant to delete | Keep it |
| Neither | Neither one tests it; fix one of them |

Reading isn't enough. Of 30 specs judged redundant by reading, one was the only
spec that caught a real mistake, a subquery missing its join condition.

A git worktree is a natural place to break code on purpose, with two catches. It
shares the one test database, and the lock in `spec/spec_helper.rb` doesn't keep
two worktrees apart, so don't run specs in both at once. It also starts without
`app/assets/builds/`, which browser specs need; `rake rspec:claude` builds it.

## Specs that could not have failed

- `expect(response.body).to include("0")` on a whole page, which always has a 0
  somewhere.
- Checking that a label is on the page when the spec's name says it checks the
  number beside it.
- "Does not raise" beside a spec that makes the same call and checks the result.
  With the feature broken, the first passed and the second failed.
- A check that blank fields are allowed, when it passes only because the factory
  leaves them blank. Write the `nil`s out.
