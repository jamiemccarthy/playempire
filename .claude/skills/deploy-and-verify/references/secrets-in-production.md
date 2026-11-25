# Secrets and env vars in production

Wiring a new value through to the running container, confirming it arrived
without printing it, telling which key it holds, what to do when a mail
provider rejects the key (SMTP `535`), and checking which registry credential
the VM holds.

## Adding a new prod env var or secret

A new prod env var must be wired through in **five places**, or it will silently be empty in the running container (and you'll diagnose it the hard way, perhaps via a `ConfigurationError` in `SolidQueue::FailedExecution`, Active Storage failing on the first upload, or migrations falling back to the pooled URL):

1. **GitHub Actions secrets UI** — for anything the deploy job consumes, use the **`production` environment**: https://github.com/jamiemccarthy/playempire/settings/environments → `production` → Add secret (or Add variable for a non-secret). Not the repository page at `/settings/secrets/actions` — secrets there are readable by every job on every pushed branch, including pull-request jobs, and the deploy job is the only one that should see production credentials. Reach for the repository page only for a secret CI itself needs, which with per-environment test credentials should be none. See the `rails-stack` skill's `references/configuration.md` § Secrets. While on that page, confirm the environment is restricted to `main` — `gh api repos/jamiemccarthy/playempire/environments/production --jq .deployment_branch_policy`, where `null` means any pushed branch can claim the environment and read every secret in it. Setting it is free on a private repo; the `rails-secrets` skill's `references/github-secrets.md` § "Declaring the environment is not the same as restricting it" has the two commands.
2. **`.github/workflows/ci.yml`** — the deploy job's `env:` block (`FOO: ${{ secrets.FOO }}`), and the guard loop below it if the var is one the app cannot run without.
3. **`.kamal/secrets-common`** — a `FOO=$FOO` line, for a secret. This file is committed and holds no values; it is what tells Kamal to read `FOO` from the deploy job's environment. Omit the line and the deploy stops with `Secret 'FOO' not found` before anything ships. Skip this one for an `env: clear:` var, which is a literal in `config/deploy.yml` and never looked up in a secrets file.
4. **`config/deploy.yml`** — add it to the `env: secret:` (or `env: clear:` for non-secrets) list, so Kamal copies it into the container.
5. **`.env.example`** — add a blank line so devs know it's expected locally too.

Skipping step 3 stops the deploy. Skipping any of the others produces a silent empty-string in prod.

If you also want the new value available to `kamal` admin commands from the
laptop, add it to the gitignored `.kamal/secrets` — `bin/secrets set FOO=... .kamal/secrets`
for a public value, or paste it in yourself for a real credential.

To verify any secret is actually present in the running container, ask for its length rather than its value:
```bash
bundle exec kamal app exec --reuse -- sh -c 'printenv <VAR_NAME> | wc -c'
```
`0` means missing or empty. Never `printenv | grep <VAR_NAME>` — that puts the live secret in the transcript, and rotation is then the only remedy.

`--reuse` runs inside the container already serving traffic; without it Kamal starts a new one and leaves the laptop's registry token on the host (see `SKILL.md` § Useful Kamal commands).

## Which value the container holds

A length shows that a value arrived, not which value. When a provider rejects a
credential that is plainly set, compare its last characters with the key you
expect, printing only a length and a match/no-match:

```bash
bundle exec kamal app exec --reuse "sh -c 'k=\"\$BREVO_SMTP_KEY\"; echo length=\${#k}; case \"\$k\" in *wxyz12) echo ends=expected;; *) echo ends=other;; esac'"
```

Put the variable's name in place of `BREVO_SMTP_KEY`, and the last six
characters of the key you expect in place of `wxyz12`, taken from the
provider's key page (Brevo's SMTP keys page showed them as of 2026-11-23).
Those six characters do land in the transcript. The page shows them to anyone
signed in, and the rest of a long key is still unguessable, so this is the one
exception to never printing part of a secret. Use no more than six.

- `length=0`: missing or empty.
- `ends=other` at a plausible length: production holds a different key from the
  one you are looking at. Usually the new value was saved somewhere the deploy
  doesn't read, or saved with no redeploy since. See the `rails-secrets` skill
  § How a secret travels.

GitHub never shows an environment secret's value once it is saved, so the
container is the only place to see what production is using. The command only
reads, but it does run in production: say so before running it.

## A provider rejects the credential: SMTP `535`

`Net::SMTPAuthenticationError: 535 5.7.8 Authentication failed` means the mail
server refused the login. The network and the plan are not the problem. The key
or login is wrong, revoked, empty, or deactivated by the provider, and retrying
won't help; production needs a working value.

1. Check which value the container holds (§ above).
2. On the provider's key page, check that key's state and when it was last
   used. Brevo deactivates an SMTP key after three months unused and emails the
   account owner when it does (as of 2026-11-23; Brevo's SMTP keys page is
   authoritative). A site that rarely sends mail can hit this with nothing else
   changed.
3. Issue a new key, save it as the `production` environment secret, and
   redeploy. Changing `.kamal/secrets` on the laptop does nothing for the
   running app.

Mail sent with `deliver_later` fails its job and reaches Sentry; Action
Mailer's delivery job doesn't retry unless the mailer adds a `rescue_from`
(checked on Rails 8.1.4). Code that wraps its sends in a `rescue StandardError`
that schedules a retry keeps retrying a bad key until its attempts run out.
Treat `Net::SMTPAuthenticationError` as permanent there: no retry, report it to
Sentry, and don't mark the recipient's address bad, because the fault is the
sender's.

## Identifying which registry credential the VM is holding

`/root/.docker/config.json` stores the token base64-encoded, so any
ordinary way of looking at it puts a live credential in the transcript.
Compare hashes instead — enough to tell two known tokens apart, useless
to anyone reading the output:

```bash
# on the host
ssh root@192.0.2.1 'python3 -c "
import json,base64,hashlib
c=json.load(open(\"/root/.docker/config.json\"))
tok=base64.b64decode(c[\"auths\"][\"ghcr.io\"][\"auth\"]).decode().split(\":\",1)[1]
print(hashlib.sha256(tok.encode()).hexdigest()[:16])"'

# locally, against a candidate held in a shell variable
printf '%s' "$TOKEN" | shasum -a 256 | cut -c1-16
```

A `KeyError` on `ghcr.io` means the host holds no registry credential.
That is the intended resting state, not a gap: nothing on the host pulls
between deploys, and ghcr.io accepts only classic PATs, whose scopes cover
the whole GitHub account rather than one repository. Sequence matters when checking: `kamal deploy` and the
non-`--reuse` `kamal app exec` forms rewrite this file, so run the check
**before** any Kamal command, or you'll be measuring the token that
command just installed rather than the one that was there.
