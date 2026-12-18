# What can actually go wrong, and what to do about it

Which threats are real for a project turns on three questions: **who can push a
branch**, **who can read the repository**, and **whether workflows run on code
from anyone outside that first group**. A project made from forty-dollar-rails starts out assuming a private repository, a small trusted group, no pull requests from outside
it, GitHub-hosted runners, and one Hetzner VM. That is a starting point, not a
property of the template — a project can be public, can take outside
contributions, or can grow hosts. Settle which shape a project is in before
using the rest of this file, because two of the sections below apply only to
some of them.

## Which shape is this project in

```bash
gh repo view --json isPrivate,visibility,forkCount
gh api repos/{owner}/{repo} --jq '{visibility, allow_forking}'
gh api repos/{owner}/{repo}/collaborators --jq '.[] | "\(.login) \(.role_name)"'
grep -rn -A6 '^on:' .github/workflows/*.yml
grep -rn 'runs-on:' .github/workflows/*.yml
```

Three answers change what matters, in descending order:

1. **Does a workflow run on code from outside the collaborator list?** Anyone
   can fork a public repository and open a pull request; on a private one only
   someone who can already see it can. Either way the question is whether that
   pull request causes a workflow run — § Pull requests from outside the
   trusted set.
2. **Who can push a branch?** That group, not the repository's visibility, is
   the reader set for the repository secret tier.
3. **Is the history world-readable?** On a public repository a committed secret
   is disclosed to everyone the moment it is pushed, and clones and forks put it
   beyond recall. On a private one the same commit is disclosed to the
   collaborator list, which is smaller and knowable. The remedy is identical —
   rotate — but the urgency is not.

## Who the adversary realistically is

Four paths exist in every project whatever its shape:

1. **A compromised dependency.** `bundle install` runs code: native extension
   builds, and every gem's own code once required. Any of several hundred
   transitive dependencies is enough.
2. **A compromised GitHub Action.** Same shape, at a different point in the
   job.
3. **A secret that reached somewhere permanent** — a transcript, a screenshot,
   a pasted log, a commit.
4. **The VM itself**, which holds whatever has accumulated on it.

A fifth exists only where workflows run on pull requests from outside the
trusted group: **code and text of an attacker's choosing, arriving in CI
whenever they like.** The next section is entirely about that one, and is safe
to skip where the answer to question 1 above is no.

All of them share a property: they get code execution or file access in a place
that already holds credentials. None of them needs to break encryption. So the
useful question is never "is this encrypted" but "what is in reach of code
running here".

## Pull requests from outside the trusted set

Being able to open a pull request does not by itself hand anyone a credential.
GitHub's rule is that "with the exception of `GITHUB_TOKEN`, secrets are not
passed to the runner when a workflow is triggered from a forked repository",
and that token is read-only on a fork's pull request. A plain `pull_request`
job triggered from a fork therefore sees neither tier's secrets.

Three things undo that, and they are the whole of what to check.

**`pull_request_target` and `workflow_run`.** Both run in the *base*
repository's context, so the rule above does not cover them: they receive
secrets and a write-scoped token. A workflow combining either with a checkout
of the pull request's own head is running an outsider's code with credentials
in the environment. GitHub's guidance is to "avoid using the
`pull_request_target` workflow trigger if it's not necessary". They also share
the default branch's Actions cache with other privileged runs, so a poisoned
cache entry can outlive the pull request and be restored by a job that does
hold secrets.

**Untrusted text substituted into a `run:` block.** A pull request title,
branch name, or body is written by whoever opened it, and `${{ github.event.… }}`
is substituted into the script before any shell sees it — so a crafted title
executes as part of the command. Pass the value in through `env:` and reference
`"$TITLE"` in the script instead; an environment variable is data rather than
source text. This is worth checking even in a job holding no secrets, because
code execution in CI is a foothold on its own.

**Whether a fork's workflow runs before a human looks at it.** Settings →
Actions → General, under "Approval for running fork pull request workflows from
contributors", offers "Require approval for first-time contributors who are new
to GitHub", "Require approval for first-time contributors", and "Require
approval for all external contributors". A private repository has a different
block, "Fork pull request workflows", whose "Send write tokens to workflows
from pull requests" and "Send secrets to workflows from pull requests" exist
precisely to switch off the protection described above — leave both off. From
the laptop:

```bash
# public repositories
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-contributor-approval

# private repositories (422s on a public one)
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-workflows-private-repos
```

One more, if a project ever moves off GitHub-hosted runners. A self-hosted
runner keeps state between jobs, so an outsider's pull request that runs on one
can leave something behind for the job after it; GitHub's wording is that they
"should almost never be used for public repositories". `runs-on:` says which a
project uses.

## Why the CI job environment is the pressure point

A job's environment has no protection at all — every secret in it is a plain
string readable by every process the job runs.

The deploy job holds the whole production set, and one of them is not like the
others: `SSH_PRIVATE_KEY` is **root on the production VM**. Not access to one
service, not a rotatable API key with a blast radius you can reason about —
root.

Four things keep that in proportion, and it is worth knowing which is doing
the work:

- **The environment tier.** Only a job declaring `environment: production` can
  see those secrets, so the test jobs — the ones that run on every branch —
  hold none of them.
- **A deployment branch policy**, restricting the environment to `main`. This
  is the one that is unset by default. Without it the tier boundary is enforced
  only by an `if:` line living in a file the pushed branch can edit. See
  `github-secrets.md`.
- **Required reviewers on the environment**, if a project wants a human in the
  loop as well: a job cannot read environment secrets until a reviewer approves
  the deployment. Worth having wherever more people can push than should be
  able to release.
- **Action pinning.** Any action handed a secret should be pinned to a commit
  SHA, with the version in a trailing comment — the comment keeps it
  readable when bumping the pin by hand. A **tag** can be repointed by
  whoever owns it, and the next deploy would hand root to whatever it then
  points at.

  In forty-dollar-rails as shipped, `webfactory/ssh-agent` is the one that receives the
  SSH key, and it is referenced by tag. Check what a project has now:

  ```bash
  grep -n 'uses:' .github/workflows/*.yml
  ```

  A 40-character hex ref is pinned; anything else is a tag. Cross-check which of
  them appear near a `secrets.` reference — that is the set that matters.

Actions that receive nothing sensitive and are GitHub- or vendor-maintained
(`actions/checkout`, `ruby/setup-ruby`, `actions/cache`,
`actions/upload-artifact`) are a lower priority, and not the same question.

## Why the repository tier is the thing to keep empty

A repository secret is readable by every job on every branch **pushed to the
repository**. Any of the compromise paths above, in any job, on any branch,
reaches it. That set is the collaborator list, not the public — a fork's pull
request gets no secrets from either tier — so a public repository does not
widen this tier's readers, and a private one does not narrow it below the
people who can push.

```bash
gh api repos/{owner}/{repo}/collaborators --jq '.[] | "\(.login) \(.role_name)"'
```

This is the entire reason forty-dollar-rails ships with keyless test jobs: no
`RAILS_MASTER_KEY`, nothing encrypted, nothing for a compromised gem to take.
The moment something goes into credentials and a test job needs a key, that
property is gone unless the key is a per-environment one that decrypts only
dummies. See `secret-map.md` § Rails encrypted credentials.

`gh secret list` answers whether a project still has the property.

**A useful check when adding anything to the repository tier:** assume a
compromised gem reads it on the next push to any branch. If that is not
acceptable, it does not belong in that tier.

## The transcript

A secret printed to a terminal is in the session record permanently. There is
no editing it out afterwards — the only remedy is rotating the secret.

This is why the project has a command guard blocking anything that would print
`.env`, `.kamal/secrets`, `config/master.key`, or a credentials key — in two
copies, one for Claude Code and one for opencode, which have to be kept in sync
— and why `bin/secrets` reports lengths rather than values. `command-guard.md`
has the details.

Two habits that follow:

- **Ask about a secret, don't fetch it.** Real credentials are the user's to
  paste into a file. `bin/secrets set` puts the value on the command line, so
  it is for public values only — a Sentry DSN, an account id, a bucket name, a
  region code.
- **Generate keys locally and never through a tool that echoes them.** Key
  generation needs no database and no production access. If an assistant is
  doing the generating, it should print the command for the human to run
  rather than running it, because its own output is the permanent record.

## The VM's accumulated credentials

`kamal app exec` **without `--reuse`** starts a new container, and first runs
`docker login` on the host with whatever registry password the invoking side
supplies. From a laptop that is a long-lived, write-scoped personal token, and
it lands in plaintext in `/root/.docker/config.json`.

That file is normally empty between deploys, because a deploy's own login uses
the short-lived `GITHUB_TOKEN`, dead once the job ends. A laptop-initiated
`app exec` replaces that with something durable, and anyone who later reaches
the file inherits read access to every private package the account owns — not
just this project's.

Use the `console` / `shell` / `dbconsole` aliases in `config/deploy.yml`, which
pass `--reuse` and run inside the container already serving traffic. Cleanup,
if it has already happened, is `docker logout ghcr.io` on the host.

## After a disclosure: rotate, don't reason

If a secret reached a terminal, a screenshot, a log, a commit, or a chat
message, treat it as disclosed and rotate it. Do not try to work out who might
have seen it — that reasoning is unreliable and the alternative is cheap.

At setup time this is genuinely cheap, because every credential is trivially
regenerable. It gets more expensive later, which is an argument for rotating
early rather than for skipping it.

Rotation is not uniform, so know which kind you have:

| Kind | Rotate by | Then |
|---|---|---|
| Service API key (Sentry, Brevo, R2, BetterStack) | Reissue in that service's dashboard | Update the `production` environment secret; redeploy |
| `SSH_PRIVATE_KEY` | Generate a new pair; replace the VM's `authorized_keys` | Update the environment secret. Assume root was exposed for the window |
| `DATABASE_URL` | Reset the role's password in Neon | Update both pooled and unpooled secrets; redeploy |
| `RAILS_MASTER_KEY` | Re-encrypt credentials with a new key | Update **every** tier holding it — a stale copy in the other tier is the classic failure |
| `email_hmac_key` | **Do not rotate casually** | It is the lookup digest; rotating it orphans every existing row. See `rails-authentication` |

That last row is the one to check before acting. Some keys are not rotatable
without a data migration, and finding that out during an incident is the wrong
time.

## A standing check

Cheap enough to run when touching the deploy path, and each has a wrong answer
that is silent:

```bash
gh secret list                                   # should be empty or justified
gh secret list --env production                  # the real production set
gh api repos/{owner}/{repo}/environments/production --jq .deployment_branch_policy
                                                 # null means any branch can deploy
grep -n "uses:" .github/workflows/ci.yml         # anything handed a secret should be a SHA
```

And, wherever the project takes pull requests from outside the group that can
push:

```bash
grep -rn 'pull_request_target\|workflow_run' .github/workflows/
grep -rn 'github\.event\.' .github/workflows/    # any of these inside a run: block
```
