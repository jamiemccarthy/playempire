# Auditing an existing repo's secrets

A pass over one project, in the order that finds the most for the least
effort. Works on this repo or on any fork.

**Establish the shape of the project first**, because it changes what several
findings mean: who can push a branch, who can read the repository, and whether
workflows run on pull requests from outside that group. The commands are in
`threat-model.md` § Which shape is this project in, and Pass 3 below repeats
the ones it needs. Do not carry the template's starting assumptions — private,
small trusted group, no outside pull requests — into a project that has since
changed any of them.

## Ground rule: the audit must not create the exposure

Every command below reports **names, paths, counts, or lengths — never
values.** This is not a stylistic preference. An audit that prints a secret has
manufactured the incident it was looking for, and the finding is then "rotate
everything I just looked at."

The trap is `grep`. Searching for a credential pattern and letting it print the
match puts the credential in the transcript:

```bash
grep -rn "sk-ant-" .        # WRONG — prints the key if it finds one
grep -rl "sk-ant-" .        # right — filenames only
grep -rc "sk-ant-" . | grep -v ':0$'   # right — counts per file
```

Use `-l` or `-c` for anything that might match a live value. Reserve `-n` for
patterns that cannot themselves be secret (a variable *name*, a YAML key).

### Write patterns that don't spell the protected paths

The command guard blocks any Bash command whose text names `.env`,
`.kamal/secrets`, `config/master.key`, or a credentials key in a way that could
print it — `.claude/hooks/deny-secret-reads.py` under Claude Code,
`.opencode/plugins/deny-secret-reads.ts` under opencode, with the same matcher
in both. It reads the command text, which means a command that *searches for*
one of those names trips it even though it would disclose nothing:

```bash
git ls-files | grep -Ei '(^|/)\.env($|\.)'   # blocked — the pattern spells .env
git ls-files | grep -Ei '(^|/)[.]env($|[.])'  # fine — same match, different spelling
```

`[.]env` matches exactly what `\.env` matches. Comments count as command text
too, so a `# written to .kamal/secrets` note above a line will block the whole
block; say "the Kamal secrets file" instead.

Labels count as well, and this is the one that surprises people mid-audit. The
hook judges each `;`-separated segment on its own, so an `echo` that names the
path blocks the whole line even though the command it introduces is allowlisted:

```bash
echo "### lint .env"; bin/secrets lint .env   # blocked — by the echo, not the lint
bin/secrets lint .env                         # fine
```

Run the checks without a label, or write the label so it does not spell the
path.

**The fix is always to rewrite the pattern, never to work around the hook.**
Do not disable it, do not pass a path in a way designed to slip past the
matcher, and do not ask the user to turn it off for an audit. If a check
genuinely cannot be expressed without reading a protected file, that is a
signal the check is wrong: every question worth asking about those files —
which names are set, whether a name has a value, how long it is — is answered
by `bin/secrets`, which the hook explicitly allows.

Verbs that name a protected file without revealing it are allowed through by
design: `ls`, `stat`, `cp`, `mv`, `rm`, `wc`, `git check-ignore`,
`git ls-files`, `git status`, `gh secret`, and `bin/secrets`. So the ignore
check and the file listing in Pass 1 work as written.

The same applies to any scanner you reach for. If you use `gitleaks`, run it in
its redacting mode so findings carry the location and rule but not the string;
check the current flag name in its `--help` rather than trusting a remembered
one. Nothing here requires such a tool — the passes below are the ones that
matter and they need only `git`, `grep`, and `gh`.

---

## Pass 1 — the working tree and git history

### Is the ignore actually in effect

An entry in `.gitignore` does nothing for a file already tracked. Ask git, not
the file:

```bash
git check-ignore -v .env .kamal/secrets config/master.key config/credentials/production.key
```

Each should report the rule that ignores it. Silence for any path means it is
**not** ignored — a finding.

### Is anything secret tracked right now

```bash
git ls-files | grep -Ei '(^|/)[.]env($|[.])|secret|[.]key$|[.]pem$|id_[rd]sa|[.]p12$|[.]pfx$'
```

Expected survivors: `.env.example`, and `config/credentials/test.key` if the
project has adopted per-environment credentials — that one is committed on
purpose. Anything else is a finding.

### Was anything secret tracked *once*

Removing a file in a later commit does not remove it from history. Anyone with
the repo has every version.

```bash
git log --all --diff-filter=A --name-only --format=format: \
  | sort -u \
  | grep -Ei '(^|/)[.]env($|[.])|secret|[.]key$|[.]pem$|id_[rd]sa'
```

This lists every path ever *added* across all branches. A `.env` here that is
absent from `git ls-files` means it was committed and later removed — the
credentials in it must be treated as disclosed and rotated. Rewriting history
does not undo a clone or a fork.

Who the disclosure reached depends on visibility — everyone if the repository
is or ever was public, the collaborator list if not — which sets the urgency,
not the remedy. The remedy is rotation either way.

### Stray copies beside the real files

Backups and experiments accumulate, and they are not covered by a rule written
for the exact name:

```bash
ls -la .env* .kamal/ config/*.key config/credentials/ 2>/dev/null
find . -maxdepth 3 -name '*.env.*' -o -maxdepth 3 -name '*.dump' -o -maxdepth 3 -name '*.sql' 2>/dev/null
```

`.env.backup`, `.env.local`, `.env.old`, a database dump in the project root —
each is a plaintext credential store that the ignore rule may or may not cover.
Re-run `git check-ignore -v` on anything you find.

### Names set, and values present

```bash
bin/secrets lint                    # structural problems in .env
bin/secrets lint .kamal/secrets     # and in the Kamal file
```

`lint` reports, by line number and never by content: empty values, duplicate
names (the later silently wins, so the earlier line is dead), lines that are not
`NAME=VALUE`, trailing whitespace that is invisible but part of the value,
CRLF endings that put a carriage return on the end of every value, and a file
other users on the machine can read. `bin/secrets perms FILE` sets it to 600.

An empty value is its own finding: it passes every structural check, satisfies
Kamal, and fails at runtime. It also makes `ENV.fetch("X") { default }` return
`""` rather than the default.

### Names documented versus names set

```bash
bin/secrets diff .env .env.example
```

Names only in `.env.example` are ones a developer following the setup never
filled in. Names only in `.env` are undocumented — a fresh clone will not know
they exist, which is how a new machine ends up with a subtly different
configuration.

### The same credential in two environments

```bash
bin/secrets same AWS_SECRET_ACCESS_KEY .env .kamal/secrets
```

`IDENTICAL` is the finding here, not the clean result: `.env` holds development
values and `.kamal/secrets` holds production ones, so a shared value means the
laptop is holding a production credential. Compare each name the two files have
in common — `bin/secrets diff` lists them.

The comparison is done on digests inside the script, so neither value is ever
held for printing, and the answer is only ever `IDENTICAL` or `DIFFERS`.

### The guard still works

One suite per copy, and both should print "all N cases pass" with the same N:

```bash
.claude/hooks/test_deny_secret_reads.py    # Claude Code
bun .opencode/test/deny-secret-reads.ts   # opencode
```

The allow cases matter as much as the block cases — a guard that blocks ordinary
work gets switched off, and then protects nothing. Differing counts, or one
suite passing a case the other fails, means the two copies have drifted; they
are hand-ported and share no source, so reconcile them before trusting either.

---

## Pass 2 — credentials hardcoded in the code

Filenames only, per the ground rule:

```bash
grep -rlE 'sk-ant-|sk-[A-Za-z0-9]{20}|ghp_|gho_|ghs_|github_pat_|AKIA[A-Z0-9]{16}|re_[A-Za-z0-9]' \
  app lib config db spec bin 2>/dev/null

grep -rl 'BEGIN [A-Z ]*PRIVATE KEY' . 2>/dev/null

grep -rlE '(postgres|postgresql|redis|amqp)://[^:@/]+:[^@/]+@' app lib config db spec 2>/dev/null
```

The third pattern catches a connection string with an inline password, which is
the most common way a real credential ends up in a config file or a spec.

Then open any file that matched and read the line yourself — do not print it
into the transcript with `grep -n`.

**Specs and fixtures are where this actually lives.** A recorded HTTP
interaction (a VCR cassette, a saved JSON fixture) captures whatever
`Authorization` header was in flight when it was recorded:

```bash
grep -rli 'authorization\|api[-_]key\|bearer ' spec/ 2>/dev/null
```

### Does the log filter cover what the app handles

```bash
cat config/initializers/filter_parameter_logging.rb
```

Compare the list against the parameter names the app actually accepts. A
parameter carrying a credential whose name matches none of the filters is
logged in full. Note that `ActiveSupport::ParameterFilter` matches partially,
so `:token` covers `secret_token` and `reset_token`.

Two things the filter does not reach, both worth checking separately:

- **Sentry does not honour `filter_parameters`.** Whether request parameters
  reach Sentry is a Sentry configuration question. See
  `rails-authentication/references/configuration.md` § Sentry recommendations.
- **A URL query string** is filtered in Rails' own logs but may be recorded
  intact by a proxy, a CDN, or an error tracker. Credentials passed in a query
  string are exposed further than the same value in a header or body.

---

## Pass 3 — GitHub configuration

### Which tier holds what

```bash
gh secret list                    # repository tier
gh secret list --env production   # environment tier
gh variable list
```

Three findings live in the comparison:

1. **Anything in the repository tier.** It is readable by every job on every
   branch. This project should need nothing there. For each name, ask which job
   needs it and why the environment tier will not do.
2. **A name in both tiers.** One copy will go stale on the next rotation, and
   the jobs reading it fail with an error that rarely names credentials. Compare
   the last-updated dates.
3. **A name in neither, that the deploy job references.** It deploys as an empty
   string — see the wiring check in Pass 6.

### Can any branch deploy

```bash
gh api repos/{owner}/{repo}/environments/production --jq .deployment_branch_policy
```

`null` means unrestricted: a run on any branch can claim the `production`
environment and read every secret in it, including one that is root on the VM.
The `if: github.ref == 'refs/heads/main'` line in the workflow is not a
substitute, because GitHub evaluates the workflow as it exists on the pushed
ref. Full reasoning in `github-secrets.md`.

```bash
gh api repos/{owner}/{repo}/environments --jq '.environments[].name'
```

An environment nobody uses still holds its secrets. Delete it or empty it.

### Who can read all this

```bash
gh repo view --json isPrivate,visibility,forkCount
gh api repos/{owner}/{repo} --jq '{visibility, allow_forking}'
gh api repos/{owner}/{repo}/collaborators --jq '.[] | "\(.login) \(.role_name)"'
```

Two different reader lists come out of this, and conflating them produces wrong
findings in both directions.

**Secrets in either tier** are readable by whoever can push a branch — the
collaborator list. A pull request from a fork receives no secrets, so a public
repository does not widen this, and a private one does not narrow it below the
people who can push.

**Anything in the working tree or in git history** is readable by whoever can
read the repository. On a public repository that is everyone, immediately and
permanently, and forks and clones put it past recall — which raises every
history finding in Pass 1 from "rotate soon" to "rotate now".

### Workflow triggers and untrusted input

```bash
grep -n -A6 '^on:' .github/workflows/*.yml
grep -rn 'pull_request_target\|workflow_run' .github/workflows/
grep -rn 'github\.event\.' .github/workflows/
```

`pull_request_target:` and `workflow_run:` are the ones to stop on. Both run in
the base repository's context with secrets available, so a workflow combining
either with a checkout of the pull request's own head gives whoever opened it
code execution alongside those secrets. Plain `pull_request:` does not — a
fork's pull request gets no secrets — and it is what forty-dollar-rails ships; confirm
rather than assume, since a workflow added later is exactly where this appears.

The third command is the injection check. A `${{ github.event.… }}` expression
inside a `run:` block is substituted into the script before the shell parses
it, and a pull request title or branch name is written by whoever opened the
pull request. The fix is to pass the value through the step's `env:` and use
`"$VAR"` in the script. Flag this wherever the project accepts pull requests
from outside the group that can push; where it does not, note it and move on.

### Whether a fork's workflow runs unattended

Only relevant where the project takes outside pull requests at all.

```bash
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-contributor-approval
gh api repos/{owner}/{repo}/actions/permissions/fork-pr-workflows-private-repos
```

One of the two applies and the other returns 422, according to visibility. On a
private repository, `send_write_tokens_to_workflows` or
`send_secrets_and_variables` being true is a finding on its own: those settings
exist to hand a fork's pull request what it is otherwise denied.

```bash
gh api repos/{owner}/{repo}/actions/permissions
gh api repos/{owner}/{repo}/actions/permissions/workflow
```

`allowed_actions` says which third-party actions may run at all,
`sha_pinning_required` whether GitHub is enforcing the pinning rule below, and
`default_workflow_permissions` what a job with no `permissions:` block inherits.

### Third-party actions

```bash
grep -n 'uses:' .github/workflows/*.yml | grep -v '^.*uses: actions/'
```

For each: does it receive a secret? Any that does should be pinned to a commit
SHA with the version in a trailing comment, because a tag can be repointed. In
forty-dollar-rails as shipped the case is `webfactory/ssh-agent`, which receives an SSH
key that is root on the VM; check which actions a given project hands secrets
to rather than assuming that is still the only one.

### Permissions

```bash
grep -n -B2 -A4 'permissions:' .github/workflows/*.yml
```

A job with no `permissions:` block inherits the repository default, which may be
broader than it needs. The deploy job here declares `contents: read` and
`packages: write` — enough to push the image with the built-in `GITHUB_TOKEN`
and nothing more.

### Dependency exposure

```bash
gh api repos/{owner}/{repo}/dependabot/alerts --jq \
  'group_by(.security_advisory.severity)[] | "\(.[0].security_advisory.severity): \(length)"' 2>/dev/null
```

This matters here for a specific reason: a compromised gem executes during
`bundle install`, inside a job that may hold secrets. forty-dollar-rails ships a scheduled
`bundler-audit` / `brakeman` / `importmap audit` workflow for this
(`.github/workflows/audit.yml`) — check it is still present and passing rather
than re-implementing it:

```bash
gh run list --workflow=audit.yml --limit 5
```

---

## Pass 4 — what each CI job can actually reach

For every job in `ci.yml`, answer two questions: which secrets are in its
environment, and does it need them.

```bash
grep -n 'secrets\.\|environment:' .github/workflows/ci.yml
```

The shape to expect: only the job declaring `environment: production` should
reference production secrets. A `test` or `lint` job referencing one is a
finding, because those jobs run on every branch.

Two subtler things worth a look:

- **Uploaded artifacts.** `actions/upload-artifact` on a log directory or a
  failure screenshot can carry whatever the app printed. Check what path is
  being uploaded, not just that the step exists.
- **`env:` at workflow level.** A variable set at the top of the file reaches
  every job, which quietly defeats per-job scoping.

---

## Pass 5 — the production host

### First, confirm which host you are talking to

Kamal resolves `config/deploy.yml` from the working directory and does not
announce which project it picked — only the service label and host in its own
output reveal it. Run an audit command from the wrong checkout and you will
produce a confident report about a different project's production server.

Every Kamal command prints `App Host:` above its output. Check it against the
project you think you are auditing before trusting a single line of Pass 5, and
pass `-c <path>` when working across several checkouts.

This matters more here than in ordinary use: the rest of this pass reads
configuration and reports it as fact, so a wrong target does not fail loudly —
it produces a plausible, wrong audit.

### What the container actually holds

Names only — `printenv` alone would print every value:

```bash
bundle exec kamal app exec --reuse -- sh -c 'printenv | cut -d= -f1 | sort'
```

Compare against `env: secret:` and `env: clear:` in `config/deploy.yml`. A name
in the container that appears in neither list came from the image or the base
environment. A name in `deploy.yml` but absent from the container never
arrived.

Then, per name that must be non-blank:

```bash
bundle exec kamal app exec --reuse -- sh -c 'printenv VAR_NAME | wc -c'
```

`0` is missing or empty. Never `printenv | grep VAR_NAME`.

### Leftover registry credentials

A laptop-initiated `kamal app exec` without `--reuse` leaves a durable,
write-scoped token on the host. Check for its presence without reading it:

```bash
ssh root@<host> "jq '.auths | keys' /root/.docker/config.json 2>/dev/null || echo 'absent'"
```

Registry names but no auth values. Between deploys this should be absent or
empty — a deploy's own login uses the short-lived `GITHUB_TOKEN`. If a registry
is listed, run `docker logout <registry>` on the host and treat the token as
disclosed.

### Who can reach the box

```bash
ssh root@<host> "wc -l < /root/.ssh/authorized_keys; ufw status 2>/dev/null | head"
```

More keys than people is the finding. Compare the count against who should have
access; the fingerprints (`ssh-keygen -lf`) identify them without exposing
anything.

---

## Pass 6 — consistency across the five places a name must appear

Most silent production failures are a name present in some places and not
others. Compare the lists directly:

```bash
# 1. declared for the container
grep -oE '^\s+- [A-Z_]+' config/deploy.yml | tr -d ' -' | sort > /tmp/a_deploy
# 2. mapped into the deploy job
grep -oE '^\s+[A-Z_]+: \$\{\{ secrets\.' .github/workflows/ci.yml | grep -oE '[A-Z_]+' | sort -u > /tmp/a_job
# 3. declared for Kamal (^[A-Z_] skips commented-out lines)
grep -oE '^[A-Z_]+=' .kamal/secrets-common | tr -d '=' | sort > /tmp/a_kamal
# 4. documented for developers
grep -oE '^[A-Z_]+=' .env.example | tr -d '=' | sort > /tmp/a_example

diff /tmp/a_job /tmp/a_kamal      # mapped but never declared, or vice versa
diff /tmp/a_deploy /tmp/a_kamal   # declared but never passed to the container
```

The second `diff` matters in one direction only. A name in `config/deploy.yml`
with no line in `.kamal/secrets-common` stops the deploy outright; a name in
`.kamal/secrets-common` that `config/deploy.yml` omits is silently dropped, and
that is the one to hunt for.

Then reconcile against `gh secret list --env production`. A name in the
workflow with no GitHub secret behind it deploys as an empty string.

This check earns its place. Run against the template on 2026-08-27 it found
`DATABASE_URL_NEON_UNPOOLED` present in the deploy job and in the Kamal secrets
file but **absent from `config/deploy.yml`** — so Kamal never passed it to
the container, and `bin/docker-entrypoint`'s
`DATABASE_URL="${DATABASE_URL_NEON_UNPOOLED:-$DATABASE_URL}"` silently falls back
to the pooled endpoint for `db:prepare`. That is the exact condition the fallback
exists to avoid. Nothing fails at deploy; migrations just become intermittently
capable of `ActiveRecord::ConcurrentMigrationError`. (That specific gap may be
fixed by the time you read this — the example is here for the *shape*, which
recurs.)

Note the shape: **a name wired through all but one of the places, with a fallback
covering the gap.** Neither a missing-secret error nor an empty-string failure —
the audit's list comparison is the only thing that surfaces it.

**Also look for orphans in the other direction:** a GitHub secret that nothing
reads. It is a live credential with no owner, it will not be rotated, and it
widens the blast radius of any compromise for no benefit.

---

## Things that look like findings and are not

Check these before writing them up. Each has cost real audit time.

- **`config/database.yml`'s `password: <%= ENV["<PROJECT>_DATABASE_PASSWORD"] %>`.**
  Generated boilerplate. The variable is set nowhere, and production connects
  via `DATABASE_URL`, which Rails merges over the whole block — so the setting
  is unreachable. It reads exactly like a forgotten credential. The right fix
  is deleting it, not provisioning it: adding that GitHub secret would put a
  real password somewhere nothing reads and nothing rotates.
- **`config/credentials/test.key` committed.** Deliberate, if the project has
  adopted per-environment credentials. It decrypts only dummy values, and
  committing it is what lets CI hold no repository secret at all. Confirm by
  opening it with `bin/rails credentials:edit --environment test` — real values
  in there would make the committed key an actual finding.
- **Dummy values in the Dockerfile's `assets:precompile` step and in CI job
  `env:` blocks.** Deliberately worthless, and required — the build and the
  test jobs must not hold real credentials.
- **`RAILS_MASTER_KEY` commented out in the test jobs.** Correct *if* the app
  still encrypts nothing — which is how forty-dollar-rails ships. If the project has
  since put something in credentials, the finding inverts: the test jobs now
  need a key, and the question becomes whether it is a per-environment one. See
  `secret-map.md` § Rails encrypted credentials.
- **A `CLOUDFLARE_ACCOUNT_ID` in `.env` and in the clear.** An account id is
  not a secret; it appears in dashboard URLs. Same for a bucket name, a region
  code, an endpoint hostname, and a Sentry DSN's project portion.

---

## Writing it up

Put the report in a gitignored directory or outside the repo, never in a
committed file. A secrets audit is
a map of where the valuables are, and committing it hands that map to everyone
with repo access.

Per finding: **location, what is wrong, who can reach it, and what to do.**
Never the value, and never enough of the value to identify it (no first six
characters, no length-plus-prefix).

Sort by who can reach it rather than by how alarming it sounds:

1. **Anything readable outside the group that should have it** — a credential
   in git history (everyone, if the repository is public; the collaborator list
   if not), or in the repository secret tier where some collaborator should not
   have it.
2. **Anything reachable by code execution in CI** — the supply-chain path.
   Everything in a job's environment on a branch anyone can push.
3. **Anything durable on the production host** that does not need to be there.
4. **Empty or missing values** that will fail at runtime rather than at deploy.
5. **Hygiene** — orphaned secrets, a name in two tiers, an unpinned action that
   receives nothing sensitive.

Close with the rotation question, since it is the one that decides whether the
audit ends in work: for each disclosed credential, is it rotatable without a
data migration? Most are. `email_hmac_key` is not — it is a lookup digest, and
rotating it orphans every existing row. `threat-model.md` § "After a
disclosure" has the per-kind table.
