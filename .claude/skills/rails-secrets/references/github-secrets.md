# GitHub secrets: the two tiers, and what you can find out from the laptop

## The tiers

GitHub stores Actions secrets at two levels, and a job sees exactly one of
them.

**Repository secrets** — Settings → Secrets and variables → Actions →
Repository secrets. Readable by **every job, on every branch pushed to the
repository**, a pull request opened from one of those branches included. There
is no way to narrow this to particular workflows or jobs.

The one place it stops is a pull request from a **fork**: "with the exception
of `GITHUB_TOKEN`, secrets are not passed to the runner when a workflow is
triggered from a forked repository". So this tier's readers are whoever can
push a branch — visibility does not change the list, and a public repository
does not expose these to the public. Two triggers opt out of that protection
and a repository setting can switch it off; see `threat-model.md` § Pull
requests from outside the trusted set.

**Environment secrets** — Settings → Environments → `production` → Secrets.
Readable only by a job that declares the environment as a top-level key:

```yaml
deploy:
  environment: production   # load-bearing — without it the secrets are invisible
```

A name existing in both tiers is shadowed by the environment copy, for the
jobs that declare the environment. Everything else reads the repository copy.
Two live values under one name is a rotation trap: update one, and the jobs
reading the other keep using a stale value.

A second gate is available on the environment itself: **required reviewers**,
under Settings → Environments → `production` → Deployment protection rules. A
job cannot read the environment's secrets until a reviewer approves. This is
independent of the branch policy below and useful wherever more people can push
than should be able to release.

**Which tier a project built from forty-dollar-rails should be using.** Everything production is
environment-scoped, and the repository tier is meant to stay empty: a fresh fork
encrypts nothing, so no test job needs a key.

That is the intent, not a guarantee about your repository. Check it:

```bash
gh secret list          # anything listed here is readable from every branch
```

Empty output means the intent still holds. If names appear, each one is a
question rather than a verdict — what needs it, does it have to be a secret at
all, and would the environment tier do instead? A project that has started using
encrypted credentials may legitimately have one here; see
`secret-map.md` § Rails encrypted credentials for the arrangement that avoids
even that.

## Declaring the environment is not the same as restricting it

This is the gap that is easy to miss, because the deploy job *looks* gated:

```yaml
environment: production
if: github.ref == 'refs/heads/main' && github.event_name == 'push'
```

`environment: production` grants access to the secrets. The `if:` line is the
only thing stopping a run on another branch from claiming the environment —
and **GitHub evaluates the workflow as it exists on the pushed ref**. A branch
that edits that line in the same commit gets the secrets.

The real gate is a deployment branch policy, set on the environment itself:

Settings → Environments → `production` → Deployment branches and tags →
Selected branches and tags → add `main`. Or as two API calls:

```bash
REPO=<owner>/<repo>

# 1. switch from "any branch" to "only branches I name"
echo '{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' \
  | gh api -X PUT repos/$REPO/environments/production --input -

# 2. name main — do this immediately; between the two calls, nothing can deploy
echo '{"name":"main","type":"branch"}' \
  | gh api -X POST repos/$REPO/environments/production/deployment-branch-policies --input -
```

Take `custom_branch_policies`, not `protected_branches`. The latter means "any
branch that has branch protection may deploy", and on a private repo branch
protection is a paid feature, so on a free plan it resolves to no branch at all
and blocks every deploy.

```bash
gh api repos/$REPO/environments/production --jq .deployment_branch_policy
```

`null` means unrestricted — any branch may deploy. That is the default, so a
project that has never set this has never had the protection. Updating the
environment leaves the secrets stored in it alone.

**This is not branch protection.** That is a separate feature, configured under
Settings → Branches, which requires status checks to pass before anything merges
to `main`. On a private repo GitHub gates it behind a paid plan — Pro for a
repo owned by a user account. Repository rulesets, the newer mechanism that
covers the same ground, are gated identically and are not a way around it: on a
private repo on the free plan, `repos/{owner}/{repo}/rulesets` and
`repos/{owner}/{repo}/branches/main/protection` both return 403 "Upgrade to
GitHub Pro or make this repository public." GitHub's own documentation agrees
as of 2026-09-12: rulesets on public repositories for Free and Free for
organizations, public and private for Pro, Team and Enterprise Cloud.

A deployment branch policy is not gated that way. Verified on 2026-08-30 against
a private repository on the free plan, where the two calls above succeeded and
both endpoints in the previous paragraph returned that 403. GitHub's
environments documentation states that free-plan environments are public-repos
only, which does not match the observed behaviour — that repository's
environment holds live secrets the deploy job reads. Re-check with the command
above rather than trusting either source.

## What GitHub will tell you, and what it will not

**Values are write-only.** Once set, no UI, API, or CLI will read a secret
back. If you need to know what a value *is*, you need the source you got it
from, not GitHub. This is why a mistyped secret is invisible until something
fails at runtime.

**Names and timestamps are readable**, which is enough to answer most
questions:

```bash
gh secret list                      # repository tier
gh secret list --env production     # environment tier
gh variable list                    # non-secret configuration
```

Both print name and last-updated date without values. Comparing the two
listings is the fast way to spot the same name living in both tiers, and the
dates are how you tell which copy is stale after a rotation.

To see what exists at all:

```bash
gh api repos/{owner}/{repo}/environments --jq '.environments[].name'
```

## Log masking is real but shallow

GitHub redacts secret values in workflow logs, replacing them with `***`. It
matches the **exact string**, so anything that transforms a value defeats it:
base64-encoding it, JSON-encoding it, splitting it across lines, or printing it
one character at a time all produce output that masking does not recognise.

Treat masking as a safety net against an accidental `echo`, never as
permission to print a secret deliberately. The same applies to a secret that
reaches a third-party service's logs — masking is a GitHub feature and stops at
GitHub's boundary.

## `GITHUB_TOKEN` is not one of your secrets

GitHub provisions `GITHUB_TOKEN` automatically for each run. It expires when
the job ends, and its permissions are whatever the workflow grants:

```yaml
permissions:
  contents: read
  packages: write   # lets the deploy job push the image to ghcr.io
```

That is why forty-dollar-rails ships with **no registry personal access token** in its
secrets — the built-in token pushes the image, and it is dead by the time the
job finishes. A long-lived personal token would be strictly worse: broader
scope, no expiry, and it would end up on the VM (see `threat-model.md`). If one
has appeared in a project's secrets since, that is worth a look.

When adding a job that needs a new GitHub permission, grant it in
`permissions:` rather than reaching for a personal token.

## Two settings that only some projects have to think about

Both live under Settings → Actions → General, and both are about pull requests
from people outside the group that can push. A project that takes none can skip
them; one that does should know which way they are set, because the defaults
differ by repository visibility and by when the repository was created.

**Public repositories** have "Approval for running fork pull request workflows
from contributors", with "Require approval for first-time contributors who are
new to GitHub", "Require approval for first-time contributors", and "Require
approval for all external contributors".

**Private repositories** have "Fork pull request workflows", whose checkboxes
are "Run workflows from fork pull requests", "Send write tokens to workflows
from pull requests", "Send secrets to workflows from pull requests", and
"Require approval for fork pull request workflows". The middle two hand a fork's
pull request exactly what the fork rule otherwise withholds.

```bash
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-contributor-approval
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-workflows-private-repos
```

Each applies to one visibility and returns 422 for the other, so the one that
errors is the one that does not apply.

## Adding a new secret

The mechanics — the four places a variable has to be wired through, and how to
confirm it arrived — are in `deploy-and-verify/references/secrets-in-production.md` § "Adding a new prod
env var or secret". The placement question is the one this file answers: if the
deploy job consumes it, it goes in the `production` environment. The repository
tier is only for something CI itself needs — and before putting anything there,
check whether it genuinely does, because a fresh project built from forty-dollar-rails needs
nothing.

## Further reading

GitHub's own secure-use reference for Actions covers ground beyond this file —
third-party action pinning, `pull_request_target` risks, self-hosted runner
exposure, OIDC as an alternative to long-lived cloud credentials:
https://docs.github.com/en/actions/reference/security/secure-use.md (accurate
as of 2026-09-03; re-check the URL if GitHub has reorganized its docs since).
