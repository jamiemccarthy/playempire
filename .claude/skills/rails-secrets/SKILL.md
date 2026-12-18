---
name: rails-secrets
description: Where every credential in this project lives, what protects it there, and who can read it — the laptop's `.env` and `.kamal/secrets`, Rails encrypted credentials, GitHub's two secret tiers, the CI job environment, and the running container. Load when adding, moving, rotating, or auditing any credential, token, connection string, or key; when deciding where a new secret belongs; when wiring a secret through CI or Kamal; when a secret might have been exposed and you need to know whether to rotate; when asking "is this safe to commit", "why does CI need a key at all", or "should this go in .env or GitHub". Also covers auditing an existing project end to end — working tree, git history, GitHub configuration, CI job reach, and the production host — and what a dummy value is for and where they are required. Use even when the question sounds casual.
---

# rails-secrets

A credential's safety is a property of **where it is**, not of what it is. The
same API key is fine in the `production` environment tier and dangerous in the
repository tier — same string, different set of readers. So this skill is
organised around locations and who can read each one.

For the mechanics of a specific job — provisioning a service's credentials at
setup time, or wiring a new variable through the four places it has to reach —
see § Related material at the bottom. This skill is the map they all assume.

## The two rules that prevent most of it

1. **Never let a value reach the transcript.** A printed secret is in the
   session record permanently, and rotating it is the only remedy afterwards.
   `bin/secrets` is the safe outlet; a command guard blocks the unsafe ones,
   in two copies (Claude Code and opencode) that are kept in sync. See
   CLAUDE.md § Secrets.
2. **A production credential belongs in the `production` environment tier and
   nowhere else.** The repository tier is readable by every job on every
   pushed branch. forty-dollar-rails is arranged so that nothing *needs* to live
   there; whether that still holds in a given project is one command, in
   `references/github-secrets.md`.

## Reading this skill in a forked project

forty-dollar-rails is a template, so every project built from it diverges the day
someone starts work. Statements here describe **what forty-dollar-rails ships** — the
starting state and the intent behind it — not what is true of your repository
now. Anywhere the difference matters, there is a command to check.

Three questions in particular are worth re-checking rather than assuming,
because their answers change the moment a project grows:

- **Whether anything lives in the repository secret tier** — `gh secret list`.
- **Whether the app has started using Rails encrypted credentials** —
  `references/secret-map.md` has the two commands.
- **Who can push, who can read, and whether workflows run on pull requests
  from outside that group.** A project made from forty-dollar-rails is
  expected to start private, with a small trusted group and no outside
  contributions, and it need not stay that way. This
  one changes which threats are real rather than just which files exist, so
  `references/threat-model.md` § Which shape is this project in leads with it.

### What this project settled

Checked against the code, not assumed — re-check with the commands above if any
of it looks stale:

- **Secrets are environment variables, not Rails encrypted credentials.**
  `config/credentials.yml.enc` and `config/master.key` exist because Rails
  generates them, but nothing in `app/`, `lib/`, or `config/initializers/`
  reads `Rails.application.credentials`. `RAILS_MASTER_KEY` is still a
  production secret, because Rails wants the key present at boot.
- **Active Record encryption is in use**, backing `EmailAddress#address`. Its
  three keys are read at boot in *every* environment, which is why the CI spec
  jobs set dummy values for them. See CLAUDE.md § Authentication.
- **Both Kamal secrets files are in place**: the committed
  `.kamal/secrets-common` holds one `NAME=$NAME` indirection per secret, and
  the gitignored `.kamal/secrets` holds real values on the laptop and wins over
  it. The deploy job in `ci.yml` guards each name against being empty.
- **Mail is Brevo over SMTP**, not Resend — `BREVO_SMTP_LOGIN` and
  `BREVO_SMTP_KEY`.
- **No LLM credential of any kind.** The project ships no AI client gem.

## The map

Who can read a secret in each place it lives:

| Location | In git? | Protected by | Readable by |
|---|---|---|---|
| `.env` | No (`/.env*` rule) | Filesystem only — plaintext | Anything running on the laptop |
| `.kamal/secrets` | No (`/.kamal/secrets` rule) | Filesystem only — plaintext | Anything running on the laptop |
| `.kamal/secrets-common` | **Yes, deliberately** | Nothing — every line is `NAME=$NAME`, no values | Everyone with repo access |
| `config/credentials.yml.enc`, if the project has one | **Yes** | Encrypted; useless without the key | Anyone holding `config/master.key` |
| `config/master.key` | No (`/config/*.key` rule) | Filesystem only — plaintext | Anything running on the laptop |
| `config/credentials/test.key`, if per-environment credentials were adopted | **Yes, deliberately** | Nothing — it decrypts only dummies | Everyone with repo access |
| GitHub **repository** secrets | n/a | Encrypted at rest, plaintext to jobs | **Every job on every branch pushed to the repo** — but not a fork's pull request |
| GitHub **environment** secrets | n/a | Encrypted at rest, plaintext to jobs | Only jobs declaring `environment: production` — *if* a branch policy is set |
| A running CI job's environment | n/a | Nothing | Every process in the job, `bundle install` included |
| Container environment on the VM | n/a | Nothing | Anyone who can reach Docker on the VM |
| `/root/.docker/config.json` on the VM | n/a | base64 — encoding, not encryption | root on the VM |
| The session transcript | — | Nothing, and it is permanent | Whoever can read the transcript, forever |

Two rows do the most work. **Repository secrets are readable from every branch
anyone can push** — that is the whole reason the environment tier exists, and
the reader set is the collaborator list rather than the repository's visibility.
And **a CI job's environment has no protection at all** — every secret in it is
available to any code that runs, which is the point of
`references/threat-model.md`.

## How a secret travels

```
  laptop .env ──────────────► development only. Never leaves.
                              (Its R2 credentials are the *development*
                              token's — the laptop never holds production's.)

  you ──► GitHub `production` environment secret
              │
              │  visible only to a job with `environment: production`
              ▼
          deploy job env  (the `Deploy with Kamal` step)
              │
              │  read by name, because the committed
              │  .kamal/secrets-common says `NAME=$NAME`
              ▼
          Kamal, which passes through only the names listed
          under `env: secret:` in config/deploy.yml
              │
              ▼
          container environment on the Hetzner VM
```

Kamal reads two files and merges them, `.kamal/secrets` second and winning on
any name it defines. In CI only the committed `-common` file exists, so every
name resolves from the job's environment. On the laptop `.kamal/secrets` holds
real values, so nothing is read from the environment and `kamal console` works
with no setup beyond `cd`.

Three consequences that catch people:

- **The laptop's `.kamal/secrets` feeds only `kamal` commands run from the
  laptop.** A deploy from GitHub Actions ignores it. So a rotated key reaches
  production in two steps: save it as the `production` environment secret,
  then redeploy. The container keeps the old value until that deploy. If the
  same name also exists as a repository secret, delete that copy rather than
  updating it too (`references/github-secrets.md`). To see which key the
  container now holds, without printing it, see `deploy-and-verify`'s
  `references/secrets-in-production.md` § Which value the container holds.

- **`config/deploy.yml` is the gate at the end.** A name present in the secrets
  files but absent from `env: secret:` never reaches the container. Going the
  other way is an error rather than a silent drop: a name under `env: secret:`
  that no secrets file declares stops the deploy with `Secret 'NAME' not found`.
- **A blank value passes every structural check.** Kamal requires the *name*,
  not a value, so a missing GitHub secret becomes an empty string in the
  container and fails at runtime rather than at deploy. Check that a secret
  has a value, not just that its name exists.

## Load when

| You're doing... | Read |
|---|---|
| Deciding where a new credential belongs, or auditing what is where | `references/secret-map.md` |
| Anything involving GitHub secrets — the two tiers, branch policy, checking them from the laptop, log masking | `references/github-secrets.md` |
| Assessing an exposure, deciding whether to rotate, or reasoning about supply-chain risk in CI | `references/threat-model.md` |
| Changing the command guard, upgrading opencode, or working out why a command was refused | `references/command-guard.md` |
| Auditing a whole project — what is stored where, what git history still holds, what GitHub and the VM are configured to allow | `references/audit.md` |

## Dummy values, and why they are not secrets

Three places need a value that is deliberately worthless. Recognising them
prevents both mistakes — treating a dummy as sensitive, and putting a real
credential where a dummy belongs.

- **`assets:precompile` in the Dockerfile** runs with dummy env vars so the
  image build never holds a real one. Details in
  `rails-stack/references/configuration.md`.
- **CI's `test` and `system-test` jobs** need a dummy for every *required*
  variable the app reads, because those jobs have no `.env` and correctly have
  no production secrets. Any short fixed string works.
- **Test credentials**, if the project ever puts something in credentials at
  all. `config/credentials/test.key` is committed on purpose — it decrypts
  nothing of value, and committing it means CI needs no repository secret and
  contributors need nothing distributed to them.

If a real value ever seems to belong in one of these, that is the signal to
reconsider the design — not to protect the dummy.

## Related material

This skill is the map. The procedures live where the work happens:

- **CLAUDE.md § Secrets** — `bin/secrets`, and the rule about never printing a
  value. How the command guard works, and why its two copies must stay in sync,
  is in `references/command-guard.md`.
- **`rails-stack/references/configuration.md` § Secrets** — the standing
  reference for the two GitHub tiers and per-environment credentials.
- **`deploy-and-verify/references/secrets-in-production.md` § Adding a new prod env var or secret** — the
  four places a new variable has to be wired through, and how to confirm it
  arrived in the container without printing it.
- **CLAUDE.md § Production Env Vars and § Third-Party Services** — which
  secret this project actually has, which service issues it, and where it is
  set. `rails-setup`, which provisioned them at setup time, was deleted when
  the site went live; nothing here depends on it.
