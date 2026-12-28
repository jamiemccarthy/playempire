# Security updates

How to find out that a gem, Ruby itself, or a GitHub Action has a published
vulnerability, and how to fix it. CLAUDE.md § "Security updates" sends a session
here when the last check is more than 24 hours old. Also read this when the user
mentions a failed Dependency Audit run, a Dependabot alert or a Dependabot PR.

Before starting, note what the user originally asked for. A security fix
interrupts that request; it doesn't replace it.

## Check for new notices

Run all of these, even if an early one fails.

```bash
git fetch origin && git status -sb          # is main behind, or ahead with an unpushed fix?
bin/bundler-audit check --update            # gems in Gemfile.lock
bundle exec ruby .claude/skills/rails-stack/scripts/audit-built-in-gems.rb   # Ruby, gems built into it, and Bundler
cat tmp/security-fixes-waiting              # fixes the user chose to wait for; usually no such file
bin/brakeman-ensure-latest
bin/importmap audit
gh pr list --author app/dependabot --json number,title,url
gh api "repos/{owner}/{repo}/dependabot/alerts?state=open&per_page=100" --jq '.[] | "\(.security_advisory.severity) \(.dependency.package.name): \(.security_advisory.summary) (fixed in \(.security_vulnerability.first_patched_version.identifier // "no version yet"))"'
```

Once they have all run, whatever they found, record the time of the check:

```bash
touch tmp/last-security-check
```

- **`Dependabot alerts are disabled` (HTTP 403) does not mean there are no
  alerts.** Say so, and offer to turn them on:
  `gh api -X PUT repos/{owner}/{repo}/vulnerability-alerts`. If the user wants
  them off, write that in CLAUDE.md so later sessions don't offer again.
- **Audit the current `Gemfile.lock` before acting on a failed run.** A scheduled
  run audits what was on GitHub that day. `gh run view <id> --json headSha` gives
  the commit, and a later commit may already have the fix.
- **If `main` has a security fix that isn't pushed**, tell the user to push it.
- **If a fix in `tmp/security-fixes-waiting` is past its date**, install it as
  below, then delete its line.

If nothing needs fixing, go on with the user's request without comment.

A finding the user chose to leave comes up again at the next check. If they want
to accept one for good, add its advisory ID to the ignore list in
`config/bundler-audit.yml`, with a comment saying why.

## Read each advisory in full

The audit prints a title and a version. The advisory page also says who is
affected and whether upgrading the gem is enough. For example, after upgrading to
kamal 2.13.0 (GHSA-4php-9m4f-pxp7), deploys stop until someone runs
`kamal proxy reboot`, which briefly interrupts requests.

Tell the user about every step beyond the upgrade before they push. Commands that
touch production are theirs to run or approve.

## Upgrade the gem

The fix goes on `main`. **Pause and ask the user how to proceed** if either is
true:

- `Gemfile` or `Gemfile.lock` has uncommitted changes.
- Another branch is checked out, and switching to `main` and back might not go
  cleanly, because of uncommitted work for example.

Otherwise switch to `main` if needed, run `git pull --ff-only` if it is behind
`origin/main`, and upgrade every affected gem in one command:

```bash
bundle update <gem> [<gem> ...] --conservative --minor
```

Then read the result:

1. **Run `bin/bundler-audit check` again.** If a gem is still reported, find out
   which of these is holding it back:
   - *The cooldown.* Bundler prints "skipped by the cooldown setting" and names
     the version, if `BUNDLED WITH` in `Gemfile.lock` is 4.0.19 or later. See
     § "When the cooldown blocks the fix".
   - *The fix is only in a new major version.* Drop `--minor`, loosen the
     `Gemfile` constraint if there is one, and do the matching check in
     `references/gems.md` § "After a gem's major version changes".
   - *Another gem requires the old version.* Find which, and update both
     together: `grep -E '^    \S|^      <gem> ' Gemfile.lock | grep -B1 '^      <gem> '`
2. **Look for a newer version than the one you installed, even if the audit now
   passes.** The advisory database can be days behind a gem's own notices. For
   each gem you upgraded, run `bundle outdated <gem>`, which marks a version
   still in its cooldown, and read the changelog up to the newest version. Then
   list the notices the gem's own repository has published:

   ```bash
   gh api 'repos/<owner>/<repo>/security-advisories?state=published' --jq '.[] | "\(.published_at) \(.severity) \(.ghsa_id) \(.summary) (fixed in \([.vulnerabilities[].patched_versions] | join(", ")))"'
   ```

   If a version you didn't install fixes a vulnerability, find out why it wasn't
   installed, from the list in step 1. If it was the cooldown, follow § "When the
   cooldown blocks the fix".
3. **Read `git diff Gemfile.lock`.** Every changed line should be a gem you named
   or one it needs. Check for major version changes, which `--minor` doesn't rule
   out.
4. **If a gem went past the version the advisory names, read its changelog for
   the versions in between.** Look for changed defaults, dropped Ruby versions, and
   anything this app uses. If those changes look fine, going further is fine. Tell
   the user what you found in one line.
5. **Run the specs and linters** (the `rails-testing` skill).

### Upgrading Bundler itself

`bundle update <gem>` doesn't change Bundler. Name the version:

```bash
bundle update --bundler=4.0.26
```

Use the newest version in the series the project is on (4.0.x here). Without a
version, the command can move to a new minor series. **Bundler's cooldown doesn't
apply to this command** (read in Bundler 4.0.26's source, 2026-12-28), so check
the release date at https://rubygems.org/gems/bundler/versions. If it is less
than 3 days old, follow the next section.

`git diff Gemfile.lock` should show only `BUNDLED WITH` and the `bundler` line
under `CHECKSUMS`. Production needs nothing else: `bundle install` in the Docker
build switches to the version in `Gemfile.lock`.

Update Bundler now and then even without a notice. The steps here rely on
messages that older versions don't print.

## When the cooldown blocks the fix

This applies whenever a version that fixes a vulnerability exists and wasn't
installed because of the cooldown. It makes no difference whether the audit
passes, or whether you installed an older version that fixes something else.
Mentioning the newer version in your report isn't enough: the user decides
whether to install it (`references/gems.md` § "Supply-chain cooldown"), and needs
the facts and a question. Bring them:

1. **The vulnerability:** what it allows, whether this app uses the affected
   part, and when the cooldown ends. Bundler prints "available in N days".
2. **A link to the gem's changelog**, or its GitHub releases page, for the fixed
   version.
3. **A quick web search for trouble.** Search for the gem's name with
   "compromised", "hijacked" or "malicious", and for recent RubyGems supply-chain
   news. Places to look: https://blog.rubygems.org, https://rubyweekly.com,
   https://www.reddit.com/r/ruby, https://rubyflow.com and
   https://rubycentral.org/news. Report what you found, or that you found
   nothing.

Then ask: install it now, or wait for the cooldown? To install it now:

```bash
bundle update <gem> --conservative --minor --cooldown 0
```

Name only the blocked gem in that command. It installs the newest version, so
check that it is the one you described to the user. CI installs a version from
`Gemfile.lock` even during its cooldown (checked 2026-12-27 with Bundler 4.0.20).

If the user would rather wait, add a line to `tmp/security-fixes-waiting`, which
git ignores: the gem, the version, the date it leaves its cooldown, and the
advisory. The daily check reads that file. Without the line nothing would raise
the fix again, because the audit can't report a notice its database lacks.

## When the vulnerable gem came with Ruby

Ruby includes some gems of its own, such as `psych`, `json` and `openssl`. The
app loads Ruby's copy unless `Gemfile.lock` has another version.
`bin/bundler-audit` reads only the lockfile, so `audit-built-in-gems.rb` checks
the rest. It checks Bundler too, whose upgrade is § "Upgrading Bundler itself".

**Override the built-in copy from the `Gemfile`.** This is almost always the
right fix, and it doesn't change Ruby:

```ruby
# Overrides the version built into Ruby 4.0.10, which has GHSA-g66p-mmhj-j648.
# Remove once .ruby-version names a Ruby that ships 5.5.4 or later.
gem "psych", ">= 5.5.4"
```

Put it outside any `group`, so it applies in every environment. Run
`bundle install`, then check which copy the app loads:
`bundle exec ruby -rpsych -e 'puts Psych::VERSION'`. If the gem is already in
`Gemfile.lock`, because another gem depends on it, upgrade it like any other gem.

**Upgrade Ruby only if that can't work:** the vulnerability is in Ruby itself, or
the gem is loaded before Bundler can choose a version, which fails with "You have
already activated ...".

**Always ask before changing the Ruby version, even for a point release.** Suggest
a minor release (4.0 to 4.1) only when neither an override nor a point release
fixes the problem. The steps are in `references/configuration.md`
§ "Upgrading Ruby".

## Commit the fix by itself

A security fix gets its own commit, on `main`, holding only the files the fix
changed: usually `Gemfile.lock`, sometimes `Gemfile`.

- **CLAUDE.md § "Git Commits" decides whether to ask first.** If it says to ask
  before security updates, or not to commit to `main`, do that.
- **Commit by path**: `git commit Gemfile Gemfile.lock -m "..."`. Then switch back
  to the branch you started on.
- **Name the gems and the advisories** in the message, along with anything left
  for a person to do, such as rebooting the proxy.

## Then stop and tell the user

Before going back to the original request, tell the user:

- what was vulnerable and what you upgraded,
- any security fix you know of and didn't install, with the facts and the question
  from § "When the cooldown blocks the fix",
- anything they have to do themselves,
- that they should push it now,
- what they had originally asked for, and that you'll continue when they say so.

Stop there. The one exception: if you already had to stop during this fix to get
the user's approval, don't stop a second time. Give the same report and continue.

## Security updates from Dependabot

The GitHub repo has Dependabot alerts and security updates turned on
(checked 2026-12-28 with `gh api repos/{owner}/{repo}/vulnerability-alerts`,
which answers 204, and `.../automated-security-fixes`). Whether malware alerts
and grouping are also on is shown at the repo's Settings → Advanced Security.
There is deliberately **no** `.github/dependabot.yml`: that file only
configures *version* updates, a PR for every new release, and routine upgrades
here are done by hand when wanted.

So every Dependabot PR is a security fix. With grouping on, there is one PR per
package type — one for gems, one for GitHub Actions — covering every vulnerable
package at once.

**For gems, make the fix locally** with the steps above. They respect the
cooldown, and Dependabot is not expected to: it resolves versions with its own
Bundler, so its PR can lock a version published hours ago. GitHub closes the PR
by itself once the same update is pushed another way.

**For GitHub Actions, or when the user prefers the PR:**

1. Let CI run on it. A red PR is not safe to merge because it is a security
   fix.
2. Read the diff: `gh pr diff <number>`. A gem PR should change only
   `Gemfile.lock`; an Actions PR only files under `.github/workflows/`.
   Anything else is a reason to stop and look.
3. If the PR moves a gem across a major version, do the matching check in
   `references/gems.md` § "After a gem's major version changes".
4. If it locks a version less than 3 days old, follow § "When the cooldown blocks
   the fix".
5. Merge it. Merging to `main` deploys, so the user merges, not Claude.
   Claude can check the diff and CI results and report back.

**The "compatibility N%" badge on the PR is not about this repo.** It is the
share of CI runs that passed in *other* public repositories that made the same
version bump, and it often rests on a handful of runs (the badge doesn't say
how many). Judge the PR by this repo's own CI and the gem's changelog. A low
score is a reason to read the changelog, not a reason to hold a security
update. (GitHub Docs, "About Dependabot security updates" § compatibility
scores, checked 2026-11-13.)

**An alert with no PR** often means no fixed version exists yet. Read the
advisory for a workaround, and check back.

**A malware alert** means a version in the lockfile is known to be
malicious, not merely buggy. It runs code during `bundle install`, on the
laptop and in CI, where secrets are reachable. Treat it as an incident:
remove the version, then follow the `rails-secrets` skill on what that
code could have read and what to rotate.

**GitHub Actions versions now only move by hand** (or when an advisory
triggers a PR). Nothing opens a PR for a routine new release, so bump the pins
in `.github/workflows/` occasionally, and whenever GitHub announces it is
retiring a version an action depends on.
