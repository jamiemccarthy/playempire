---
name: ai-features
description: >
  Reaching an LLM from this Rails app: choosing a client gem (the Gemfile ships none),
  routing calls through Cloudflare AI Gateway, deciding whether the app or Cloudflare
  holds the provider key, pgvector embeddings and RAG, and rate-limit handling in
  background jobs. Load when writing code that calls Claude or another LLM, setting up
  or debugging the AI Gateway initializer, working with pgvector / nearest_neighbors, or
  debugging 401 / x-api-key errors from a provider.
---

# AI features in this project

**No AI client gem is in the Gemfile.** The base repo used to pin
`langchainrb` + `ruby-anthropic`; both went dormant, so the client is now a
per-project choice. Pick one from the `rails-stack` skill's
`references/gem-shortlist.md` § "AI and LLM clients" — the short version is
`ruby_llm` for several providers, `anthropic` or `openai` for one.

What this skill covers is what stays true whichever client you pick: the
Cloudflare AI Gateway path in front of it, embeddings and retrieval, and the
job-level failure handling.

The gateway setup is non-obvious and easy to misconfigure. **Before wiring a
client, read `references/cloudflare-ai-gateway-setup.md`.** Before debugging a
failing call, read `references/troubleshooting.md`.

## The gateway path

All provider calls go through Cloudflare AI Gateway. **Don't call
`api.anthropic.com` (or `api.openai.com`) directly.** The gateway gives
centralized logging, caching, cost visibility, and rate limiting, and with BYOK
it holds the provider key so the app never has one.

The base URL, for Anthropic:

```
https://gateway.ai.cloudflare.com/v1/#{account_id}/#{gateway_id}/anthropic/
```

Swap the last segment for another provider. **Keep the trailing slash.** Some
clients join paths and some concatenate; a client that concatenates turns a
missing slash into `.../anthropicv1/messages`, which fails confusingly.

Three headers do the work:

| Header | Carries |
|---|---|
| `cf-aig-authorization` | `Bearer <gateway auth token>` — the *Cloudflare* token, not the provider key |
| `cf-aig-byok-alias` | Which stored provider key to use, when it isn't aliased `default` |
| `x-api-key` | Must be **absent** — see below |

**The `x-api-key` rule is the one that catches people.** Cloudflare only
substitutes the stored BYOK key when the incoming request carries no
`x-api-key` of its own. A client that always sends an auth header — most do,
since normally you'd want that — silently defeats BYOK, and the provider
answers with an authentication error that looks like a bad key rather than a
misconfigured gateway.

So the client-specific question, whichever gem you choose, is: **how do I set a
custom base URL and suppress the default auth header?** Answer that first, then
verify with the curl bisection in `references/diagnostic-tests.md` before
writing feature code. Put the answer in one initializer and one thin wrapper —
the call sites shouldn't know about any of this.

## Two key arrangements — both supported, know which you're on

Everything goes through the gateway either way. What differs is who holds the
provider key. This repo is deliberately agnostic; a project picks one and
deletes the other from `.env.example`, `config/deploy.yml`, and the CI
workflow.

**Option A — direct key.** The app holds the provider key; the gateway proxies.

| Var | Where it comes from |
|---|---|
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account ID; same for both environments |
| `CLOUDFLARE_GATEWAY_ID` | The gateway's slug — one per environment |
| `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` | The provider's console |

**Option B — BYOK.** Cloudflare holds the provider key; the app never has one.

| Var | Where it comes from |
|---|---|
| `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_GATEWAY_ID` | as above |
| `CF_AIG_TOKEN` | Per-gateway auth token, from the gateway's Settings page |
| `CF_AIG_BYOK_ALIAS` | The provider-key alias, from the gateway's Integrations page |

**Which to pick.** BYOK is the stronger position — a leaked secrets file or
a compromised container exposes no provider key, and rotation is a dashboard
change rather than a deploy. It costs more setup, and it has the `x-api-key`
failure mode described above, which is the single most common way this gets
misconfigured. Direct-key is a reasonable place to start; moving to BYOK later
touches the client wrapper and the env vars, not the call sites.

**Before debugging any auth failure, establish which one this project is on.**
The two look alike — both carry a Cloudflare account ID and gateway ID — and
the symptoms differ completely. Read `.env.example` and `config/deploy.yml`
rather than assuming; a half-migrated project with both a provider key and a
BYOK alias set will behave as direct-key, because the client's own auth header
stops Cloudflare substituting anything.

## Guard the initializer against the Docker build

Whatever the initializer reads, wrap it:

```ruby
if ENV["SECRET_KEY_BASE_DUMMY"].blank?
  # ... client configuration ...
end
```

`assets:precompile` boots the app in production mode during the image build,
with no real credentials. See the `rails-stack` skill's
`references/configuration.md` for why, and for the matching list of dummy env
vars the Dockerfile sets.

## Verifying the wiring

Run the curl bisection in `references/diagnostic-tests.md` before debugging
anything in Ruby. It isolates whether the problem is Cloudflare config, the
gateway auth token, the BYOK alias, or the client's headers — four causes that
produce similar-looking 401s. The reference also has a console smoke test.

## Looking up Cloudflare docs

Use the Cloudflare documentation search tool from whichever Cloudflare MCP
server this project has configured (the tool name ends in
`search_cloudflare_documentation`; the prefix depends on the server, and
`.mcp.json` is per-install). Prefer it over relying on training data — the AI
Gateway BYOK / Authenticated
Gateway / Provider Keys terminology has shifted repeatedly; confirm against
current docs. Useful queries:

- `AI Gateway Anthropic universal endpoint URL path messages` — the base URL shape, and whether `/v1/messages` is appended by the client or the gateway
- `AI Gateway integrations provider keys BYOK authenticated gateway header` — the auth model and which header carries which token
- `AI Gateway authentication` — creating and verifying the gateway auth token
- `AI Gateway troubleshooting 401` — the official checklist for upstream auth errors

## Troubleshooting quick reference

| Symptom | Likely cause | See |
|---|---|---|
| 401 with URL `api.anthropic.com` | Custom base URL not applied — some clients ignore a constructor argument and need module-level config | `references/troubleshooting.md` |
| 400/404 with URL `…/anthropicv1/messages` | Missing trailing slash on the base URL | `references/troubleshooting.md` § "URL has anthropicv1 smashed together" |
| 401, body says `x-api-key header is required` | Cloudflare didn't substitute the BYOK key — wrong gateway token, missing `cf-aig-authorization`, or gateway not authenticated | `references/troubleshooting.md` § "Anthropic says x-api-key required" |
| 401, body says `invalid x-api-key` | The client's own auth header reached the provider; it must be suppressed | `references/troubleshooting.md` § "Anthropic says invalid x-api-key" |
| Cloudflare shows "No logs exist for this gateway" | The request never reached Cloudflare — the client is going direct | `references/troubleshooting.md` § "No CF logs after request" |
| Client is `nil` in the console | An env var is missing under `bundle exec rails c` | `references/troubleshooting.md` § "Gateway config absent in console" |

## Rate-limit handling in background jobs

When a job calls an LLM and gets a 429, letting it propagate leaves in-flight
records stuck in a transient state forever. Handle it with `retry_on` plus an
exhaustion block that finalizes state:

```ruby
class MyAiJob < ApplicationJob
  retry_on RATE_LIMIT_ERROR,
           wait: ->(executions) { [ 10, 20, 40 ][executions - 1] || 40 },
           attempts: 4 do |job, error|
    # Exhausted — finalize the records so they don't sit in a transient state
    klass_name, ids = job.arguments
    klass = klass_name.constantize
    klass.where(id: ids).find_each { |r| r.mark_failed! if r.processing? }
    Rails.logger.warn { "MyAiJob exhausted #{job.executions} attempts for #{klass_name} #{ids.inspect}" }
  end

  def perform(klass_name, ids)
    # ... call the LLM ...
  end
end
```

**`RATE_LIMIT_ERROR` is a placeholder — the class depends on the client.** A
Faraday-based gem surfaces `Faraday::TooManyRequestsError`; the official SDKs
raise their own (`Anthropic::Errors::RateLimitError`, `OpenAI::Errors::RateLimitError`).
Confirm against the gem you chose rather than guessing — a `retry_on` naming a
class that never gets raised fails silently, which is the worst version of this
bug.

Notes:

- **`wait:` is a lambda, not a symbol.** ActiveJob ships `:exponentially_longer`, but it doesn't tune well for gateway rate limits — explicit 10/20/40 second steps are easier to reason about and easier to assert in specs.
- **Start with the rate-limit class only.** Don't pre-emptively retry 503s or overload errors. Easy to extend when Sentry shows real cases; harder to walk back an over-broad retry that swallows real bugs.
- **Confirm the exhaustion block fires once, not once per retry.** Sentry should see a single event for the whole exhausted run.
- **`retry_on` registrations are additive** across disjoint exception classes, so a malformed-response retry and a rate-limit retry coexist fine.
- **A content-policy refusal is not a rate limit.** A response flagged as a refusal will refuse again on retry — wasted tokens. Treat it as an immediate failure with its own log line.

## pgvector, embeddings, and RAG

Embeddings are stored in pgvector columns on Active Record models. Similarity
queries use the `nearest_neighbors` scope:

```ruby
Model.nearest_neighbors(:embedding, query_embedding, distance: "cosine").limit(5)
```

**That scope comes from the `neighbor` gem, which is not in the Gemfile.** Add
it when you build the first embedding feature; nothing else pulls it in.

**Anthropic has no embeddings endpoint**, so embedding work needs a second
provider even on an all-Claude project:

- **Cloudflare Workers AI** (e.g. `@cf/qwen/qwen3-embedding-0.6b` — 1024-dim, 8192-token window, native cosine). Same Cloudflare account as the gateway, but a **different auth model from BYOK**: Workers AI is a Cloudflare-native product and wants a Cloudflare API token in `Authorization: Bearer`, on top of the gateway token.
- **OpenAI embeddings** (e.g. `text-embedding-3-small`) — the ecosystem default, at the cost of a second vendor relationship and key.

Put whichever you pick behind a thin adapter so call sites stay
provider-agnostic. Embedding models change often and a single-file swap is the
right shape.

The retrieval pattern itself is short:

1. Embed the source text via your chosen provider.
2. Store it in a pgvector column.
3. At query time, embed the user's query and find similar records with `nearest_neighbors`.
4. Pass the retrieved records as context alongside the query to the LLM.

This is most of what a RAG library would do for you, which is why the base repo
no longer ships one.
