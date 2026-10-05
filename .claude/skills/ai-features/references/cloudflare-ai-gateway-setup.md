# Cloudflare AI Gateway setup for this project

This file documents Cloudflare AI Gateway in **BYOK + Authenticated Gateway**
mode: why each piece is the way it is, and what happens if you change it.
**Read end-to-end before modifying the gateway, the initializer, or the env
vars.** The pieces interlock and the working combination is not guessable.

**BYOK is one of two supported arrangements**, not the repo's only path. The
simpler one — the app holds the provider key and the gateway just proxies —
needs almost none of this file: set the base URL, send your key as normal, done.
See `ai-features` SKILL.md § "Two key arrangements" to decide, and come back
here once you've chosen BYOK. Everything below assumes that choice.

## The big picture

In **BYOK + Authenticated Gateway** mode:

- The real Anthropic API keys (`sk-ant-...`) are stored in Cloudflare's Secrets Store, attached to each gateway as a **Provider Key** (the dashboard's term for a BYOK entry). They never appear in the Rails app or its env vars.
- The Rails app sends each request to the gateway with a **gateway authentication token** in the `cf-aig-authorization` header. CF validates that token, then injects the corresponding stored Anthropic key as `x-api-key` upstream.
- This gives us per-environment analytics, rate limiting, cost limiting, and key rotation entirely on the CF side, with one secret per environment in the app instead of two.

## Two tokens, never confuse them

There are two distinct token types involved, and conflating them caused most of the failures we hit during initial setup. They are stored and used in completely different places:

| Token type | Looks like | Where it lives | What it does |
|---|---|---|---|
| **Anthropic API key** (Provider Key) | `sk-ant-api03-...` | Cloudflare AI Gateway → Integrations → Provider Keys; managed via Secrets Store | CF injects it upstream as `x-api-key` to Anthropic |
| **AI Gateway authentication token** | `cfut_...` | Cloudflare AI Gateway → gateway → Settings → "Create authentication token"; copied into the app's `CF_AIG_TOKEN` env var | Authenticates the app's request to the gateway via the `cf-aig-authorization` header |

Both are per-environment: one Anthropic key for dev and a different one for prod, and likewise one gateway auth token per gateway.

The convention used here is to name each Anthropic key after the environment it serves (e.g. `<app>-development-claude-api-key-<date>` / `<app>-production-…`) and to add each one to its corresponding CF gateway as a Provider Key with the **same name as its alias**. Since neither is aliased `default`, every request must include the alias header.

## Cloudflare dashboard

Bookmark the gateway pages you'll come back to: each gateway's **home**, **Logs** (first place to look when debugging), **Settings** (Authenticated Gateway toggle, "Create authentication token" button), and **Integrations** (Provider Keys / BYOK config). The convention is one gateway per environment — typically `<app>-development-gateway` and `<app>-production-gateway`.

## Required CF dashboard configuration (per environment)

For each gateway (one per environment):

1. **Enable Authenticated Gateway** — Settings → toggle on "Authenticated Gateway". This is a prerequisite for BYOK. Without it, CF accepts anonymous requests and does not perform the BYOK substitution.
2. **Create the gateway auth token** — Settings → "Create authentication token". CF generates a `cfut_...` token. Save it; the dashboard does not show it again. Put the dev token in `.env`, the prod token in `config/deploy.yml`'s `env.secret` block.
3. **Add the Anthropic key as a Provider Key** — Integrations → Provider Keys → Add API Key → select Anthropic → paste `sk-ant-...` → set the alias to a name that identifies the environment (e.g. `<app>-{env}-claude-api-key-<date>`). The "alias" is what `cf-aig-byok-alias` must match.

If you ever rotate the Anthropic key, you do it entirely in the CF dashboard — no app deploy needed. If you rotate the gateway auth token, deploy a new env var.

## Required app-side configuration

### Env vars

| Var | Dev (`.env`) | Prod (Kamal `deploy.yml`) | Notes |
|---|---|---|---|
| `CLOUDFLARE_ACCOUNT_ID` | account ID hex | same | Same for both envs |
| `CLOUDFLARE_GATEWAY_ID` | dev gateway slug | prod gateway slug | Goes in the URL path |
| `CF_AIG_TOKEN` | dev `cfut_...` | prod `cfut_...` | The gateway auth token created in step 2 above. Treat as a secret. |
| `CF_AIG_BYOK_ALIAS` | dev alias | prod alias | Must match the alias set on the Provider Key in the CF dashboard |

`CF_AIG_TOKEN` belongs in `env.secret` in `deploy.yml` (Kamal pulls it from `.kamal/secrets`). The other three can go in `env.clear`.

### How the env vars actually reach the running app

The plumbing is different in dev and prod. Both paths end at the same place — `ENV["..."]` reads in `config/initializers/anthropic.rb` — but the channels in between are completely separate.

**Development:**

```
.env (gitignored, on the developer's laptop)
  └─→ dotenv-rails reads it at Rails boot
      └─→ ENV["..."] available in process
          └─→ config/initializers/anthropic.rb reads ENV[...]
```

`bin/dev` (Foreman) reads `.env` independently before launching processes — that path also works. `bundle exec rails c` relies on `dotenv-rails` (in the development/test gem group) to populate `ENV` at boot. Without it, the console starts with no `CF_*` vars and the initializer's guard short-circuits silently.

**Production:**

```
GitHub repo → Settings → Environments → "production"
  ├─ Secrets:   CLOUDFLARE_ACCOUNT_ID, CF_AIG_TOKEN, RAILS_MASTER_KEY, ...
  └─ Variables: CLOUDFLARE_GATEWAY_ID, CF_AIG_BYOK_ALIAS
                (non-sensitive; not auto-masked in workflow logs)
                              │
                              ▼
.github/workflows/ci.yml → "Deploy with Kamal" step
  env:
    CLOUDFLARE_ACCOUNT_ID: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}   # secrets.*
    CF_AIG_TOKEN:          ${{ secrets.CF_AIG_TOKEN }}
    CLOUDFLARE_GATEWAY_ID: ${{ vars.CLOUDFLARE_GATEWAY_ID }}      # vars.*
    CF_AIG_BYOK_ALIAS:     ${{ vars.CF_AIG_BYOK_ALIAS }}
                              │
                              ▼
Runner shell environment (the deploy job's container)
                              │
                              ▼
committed .kamal/secrets-common holds `FOO=$FOO` (an indirection, no value)
                              │
                              ▼
bundle exec kamal deploy
  ├─ reads .kamal/secrets-common, resolving each name from the job's env
  ├─ builds the Docker image (image does NOT contain these values — they're injected at run time, not bake time)
  ├─ pushes the image to the registry
  ├─ SSHes to the Hetzner VM
  └─ docker run --env CF_AIG_TOKEN=... --env CLOUDFLARE_GATEWAY_ID=... ...
                              │
                              ▼
ENV["..."] available in the container's Rails process
                              │
                              ▼
config/initializers/anthropic.rb reads ENV[...]
```

Two non-obvious points in the prod path:

- **`secrets.*` vs `vars.*` matters.** GitHub keeps the two namespaces separate. `${{ secrets.CLOUDFLARE_GATEWAY_ID }}` resolves to an empty string if that name only exists under Variables. Available because the deploy job has `environment: production` (without that, neither `secrets` nor `vars` from the production environment scope are visible).
- **`config/deploy.yml` is the gatekeeper.** Kamal only forwards env vars to the container that are explicitly named under `env.clear` (visible to anyone with shell access to the VM) or `env.secret` (read from `.kamal/secrets` and not echoed). A var named in the secrets files that isn't listed in `deploy.yml` is silently ignored. Whenever you add a new env var, you must touch all four: GH (Secret or Variable), `ci.yml` (which `${{ }}` namespace), `.kamal/secrets-common` (a `FOO=$FOO` line), and `deploy.yml` (which env section).
- **Image is not the channel.** The Docker image itself doesn't contain prod env values; they're passed via `docker run --env` at container start. So a leaked image is much less interesting than a leaked `.kamal/secrets`.
- **Workflow log masking is namespace-dependent.** Anything pulled via `secrets.*` is auto-masked in CI logs (any accidental `echo` shows up as `***`). Variables (`vars.*`) are not masked. Don't `set -x` in the deploy script unless you've audited every value as non-sensitive.

### The initializer

Three of these are true no matter which client gem you pick:

1. **`cf-aig-authorization: Bearer {CF_AIG_TOKEN}`** authenticates *us to the gateway*. If it's wrong or missing, CF returns 401 with a `cf-ray` header but no `request_id` — the giveaway that the request never reached the provider.
2. **`cf-aig-byok-alias: {alias}`** tells CF which stored Provider Key to inject. If it's wrong or missing and no Provider Key is aliased `default`, CF either errors or skips substitution.
3. **Guard on `SECRET_KEY_BASE_DUMMY`** — a project-wide convention. Credential reads must be skipped during the Docker `assets:precompile` step or the image build crashes. See the `rails-stack` skill's `references/configuration.md`.

The other three depend on the client, and the shapes below recur even though
the specifics won't match your gem:

4. **Where the base URL has to be set.** Some clients accept it on the constructor, some only at module level, and at least one accepts it on the constructor and then ignores it at request time — the worst case, because the attribute reads back correctly while requests still go to the provider directly. Verify by looking at where a failing request actually went, not at what the config says.
5. **Trailing slash on the base URL.** A client that builds the request URL by string concatenation rather than URL joining turns `.../anthropic` + `v1/messages` into `.../anthropicv1/messages`. Keep the slash; it costs nothing if the client joins properly.
6. **Suppressing the client's own auth header.** CF's BYOK substitution is "fill if absent", not "always replace" — if the client sends `x-api-key: anything-at-all`, CF forwards it unchanged and BYOK never fires. Every client sends one by default, so every client needs some way to empty it: a header override, a middleware, or a documented "no auth" mode.

**Worked example — `ruby-anthropic` v0.4.** The base repo used to pin this gem
and it hit all three. Kept because it shows what the fixes look like in
practice, *not* because it's the current client: module-level
`Anthropic.configure` (the constructor kwarg was accepted and ignored);
`uri_base` with a trailing slash (the gem concatenated); and
`access_token = "byok"` as a placeholder with `extra_headers` setting
`"x-api-key" => nil`, since `extra_headers` won on conflict in that version.
The same three problems will appear in a different arrangement with whatever
client you choose.

## Choosing among the auth models

This file documents BYOK + Authenticated Gateway in full because it's the
fiddliest of the options and the one worth writing down. It is **not** the only
supported arrangement — see the `ai-features` SKILL.md § "Two key
arrangements". The trade-offs:

- **Direct key through the gateway** (no BYOK): the provider key lives in `.env` and production secrets. One more secret per environment, and rotation means a redeploy. In exchange, setup is a single value and there is no `x-api-key` suppression problem to solve — the client sends its key and Cloudflare passes it along. A reasonable place to start.
- **BYOK, unauthenticated gateway**: don't. Anyone who guesses the gateway URL can spend your money through it. If you use BYOK, authenticate the gateway.
- **BYOK + Authenticated Gateway** (documented here): the app holds no provider key at all, and rotation happens in the Cloudflare dashboard without a deploy. Costs the setup below, and requires the client to send no auth header of its own.
- **Aliasing keys by environment rather than as `default`**: makes each key self-documenting in the CF dashboard and lets you add a second key per environment later without renaming. Costs one extra env var, `CF_AIG_BYOK_ALIAS`.

## What changes if we add a second Anthropic key per environment

If a second BYOK key is added (e.g. for embeddings on a different rate-limit tier), update `CF_AIG_BYOK_ALIAS` in the relevant env to point to whichever key that code path should use, **or** call sites that need the other key must override `cf-aig-byok-alias` per request. There's no global "use this key for messages, that key for embeddings" routing — the alias is per request.

## Libraries that build their own client

Anything that wraps a provider SDK — a RAG or agent library, a multi-provider
client — constructs its own HTTP client somewhere inside. Whether your gateway
configuration reaches that client depends on how the wrapper is built:

- If the wrapper instantiates the SDK's client and the SDK reads **module-level** config, your settings apply and nothing extra is needed.
- If the wrapper builds its own connection, or passes explicit constructor arguments, your settings are bypassed and calls go straight to the provider.

**Check rather than assume**: make one call through the wrapper and confirm it
appears in the Cloudflare gateway log. An absent log entry is the whole answer
— the request never reached CF.
