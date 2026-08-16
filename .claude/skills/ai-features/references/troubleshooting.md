# Troubleshooting the LLM + Cloudflare AI Gateway path

Each section below corresponds to a specific symptom hit while wiring this up. Match by the **exact** error string or URL — the nearby errors look superficially similar but have different causes.

**Symptoms and causes here are client-independent; the fixes are not.** They
were written against `ruby-anthropic` v0.4, which the base repo no longer
ships. Every failure below comes from Cloudflare's behavior or the provider's,
so the diagnosis still holds whatever client you use — but where a fix says
`Anthropic.configure`, `uri_base`, or `extra_headers`, translate to your
client's equivalent for "set the base URL" and "suppress the auth header."
Pick a client from the `rails-stack` skill's `references/gem-shortlist.md`.

When in doubt about *where* the failure is happening, run the curl bisection in `diagnostic-tests.md` first. It cleanly separates "CF / dashboard problem" from "app problem".

The CF dashboard logs view (Cloudflare → AI Gateway → your gateway → Logs) is the second-most-useful debugging surface after the Faraday error string. Each entry shows the exact upstream payload, the upstream response, and CF-side annotations (`cf-aig-*` headers). If your failed request is in there, the request reached CF; if it's not, it never did.

## Request hits api.anthropic.com

**Symptom:** Faraday raises with the URL `https://api.anthropic.com/v1/messages` even though `Anthropic.configuration.uri_base` is set to a CF gateway URL.

```
Faraday::UnauthorizedError: the server responded with status 401 for POST https://api.anthropic.com/v1/messages
```

**Cause:** `ruby-anthropic` v0.4 ignores `uri_base:` passed to `Anthropic::Client.new` — the kwarg is accepted and stored on the client instance (so `client.instance_variable_get(:@uri_base)` returns it), but the request-building code reads from `Anthropic.configuration.uri_base` instead.

**Fix:** Configure at module level in the initializer:

```ruby
Anthropic.configure do |c|
  c.uri_base = "..."  # not Anthropic::Client.new(uri_base: ...)
end
```

Then `Anthropic::Client.new` (no kwargs) picks it up. This is the canonical pattern; see SKILL.md for the full snippet.

**Verification:** the next request should hit `gateway.ai.cloudflare.com` (visible in the Faraday URL on failure, or in the CF dashboard logs on success).

## URL has anthropicv1 smashed together

**Symptom:** Faraday error mentions a URL like `https://gateway.ai.cloudflare.com/v1/.../anthropicv1/messages` — note `anthropicv1` with no slash between them. Status is usually 400.

**Cause:** `ruby-anthropic` builds the request URL by string concatenation (`uri_base + "v1/messages"`), not by URL joining. A `uri_base` without a trailing slash collapses the path.

**Fix:** add a trailing slash to `uri_base`:

```ruby
c.uri_base = "https://gateway.ai.cloudflare.com/v1/#{account_id}/#{gateway_id}/anthropic/"
```

This is non-cosmetic. Other CF SDKs in other languages may URL-join properly; `ruby-anthropic` does not.

## Anthropic says x-api-key required

**Symptom:** request reaches Anthropic (visible in CF dashboard logs as a successful forward) but Anthropic responds with:

```json
{"type":"error","error":{"type":"authentication_error","message":"x-api-key header is required"}}
```

**Cause:** CF received the request, didn't reject it (so the gateway auth succeeded or wasn't enforced), but didn't substitute a BYOK key either, so it forwarded a request without `x-api-key` upstream.

The most likely sub-causes, in order:

1. **`cf-aig-byok-alias` is missing or wrong.** None of the stored Provider Keys is aliased `default`, so CF needs the alias header to know which key to inject. Confirm the env var matches the alias shown in the Integrations dashboard.
2. **No Provider Key configured for this gateway.** Check the Integrations page — should list at least one Anthropic key.
3. **Gateway is not in Authenticated mode** AND no Provider Key has alias `default`. Without authenticated mode, CF sometimes skips BYOK entirely and acts as a transparent proxy.

**Fix:** confirm in this order:

1. Integrations page shows the expected Anthropic Provider Key with the expected alias.
2. Settings page shows Authenticated Gateway is enabled.
3. App is sending `cf-aig-byok-alias` with the matching string. Check via `Anthropic::Client.new.instance_variable_get(:@extra_headers)`.
4. App is sending `cf-aig-authorization: Bearer cfut_...` with the gateway auth token (not an Anthropic key, not an account-level CF API token).

## Anthropic says invalid x-api-key

**Symptom:** request reaches Anthropic (visible in CF logs) but Anthropic responds:

```json
{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}
```

**Cause:** CF forwarded the request with `x-api-key` set to whatever the client sent — *not* the stored BYOK key. CF's BYOK substitution is "fill if absent", not "always replace". When `ruby-anthropic` emits its built-in `x-api-key` header (sourced from `access_token`), CF leaves it intact.

**Fix:** suppress `x-api-key` from the outgoing request via `extra_headers`. In v0.4 of the gem, `extra_headers` wins on conflict, so:

```ruby
c.extra_headers = {
  "cf-aig-authorization" => "Bearer #{token}",
  "cf-aig-byok-alias"    => alias_name,
  "x-api-key"            => nil
}
```

Setting `access_token = "byok"` (or any placeholder) keeps the gem happy at construction time; the `nil` in `extra_headers` is what actually empties the wire-level header.

If a future version of `ruby-anthropic` no longer honors `extra_headers` overrides for the built-in `x-api-key`, the bulletproof fallback is a Faraday middleware that deletes the header on the way out. Sketch:

```ruby
class StripXApiKey < Faraday::Middleware
  def on_request(env) = env.request_headers.delete("x-api-key")
end
```

…then patch into the gem's connection. Run `bundle show ruby-anthropic` to confirm version before assuming the simple `extra_headers` path still works.

## CF rejects with 401 (no Anthropic involvement)

**Symptom:** Faraday 401, but the response has CF headers (`cf-ray`, `server: cloudflare`) and **no** Anthropic `request_id`. The CF dashboard log entry shows the request was rejected at the gateway, never forwarded.

**Cause:** the gateway auth token (`cf-aig-authorization`) is wrong, expired, or in the wrong header.

**Fix:** confirm that:
- `CF_AIG_TOKEN` is the value created via the gateway's Settings → "Create authentication token" button (not an account-level CF API token, not the stored Anthropic key alias).
- The header is `cf-aig-authorization` with value `Bearer <token>` (note "Bearer " prefix is required).
- If the token was rotated, the new one is in `.env` and `bundle exec rails c` was restarted to pick it up.

If unsure whether the token is valid, run the curl test in `diagnostic-tests.md` § "Curl bisection" — it'll show you exactly what CF returns for that token alone.

## No CF logs after request

**Symptom:** a request fails, but the CF dashboard logs view says "No logs exist for this gateway" or doesn't show the request.

**Cause:** the request never reached CF. Either:
- The client is hitting `api.anthropic.com` directly (see § "Request hits api.anthropic.com" above), or
- DNS/network failure before reaching CF, or
- The URL has a typo and the request is hitting some unrelated host.

**Fix:** check the failing Faraday URL. If it's `api.anthropic.com`, fix the `uri_base` config. Otherwise check connectivity to `gateway.ai.cloudflare.com`.

## Gateway config absent in console

**Symptom:** in `bundle exec rails c`, `Anthropic.configuration.uri_base` is nil or the default Anthropic value — the `Anthropic.configure` block in the initializer never ran.

**Cause:** the initializer ran but the `if account_id.present? && ... && alias_name.present?` guard failed because at least one env var is missing.

**Fix:** check each env var:

```ruby
ENV["CLOUDFLARE_ACCOUNT_ID"]
ENV["CLOUDFLARE_GATEWAY_ID"]
ENV["CF_AIG_TOKEN"]
ENV["CF_AIG_BYOK_ALIAS"]
```

If any are nil under `bundle exec rails c` but present under `bin/dev`, the issue is `.env` loading — Foreman reads `.env` itself, but `rails c` doesn't unless `dotenv-rails` is in the Gemfile. (At time of writing, `dotenv-rails` was added to fix exactly this.)

If env vars are all present but the gateway config still doesn't take effect, the `Anthropic.configure` block is raising and being swallowed somewhere. Add a `Rails.logger.warn` at the top of the initializer to confirm it's being executed, and log inside the block to surface the exception.

## Initializer doesn't run at all

**Symptom:** even after editing `config/initializers/anthropic.rb`, `Anthropic.configuration.uri_base` is the default Anthropic value (or nil), and changes don't take effect.

**Cause:** `bundle exec rails c` was started before the edit. Initializers run once at boot; the running console doesn't reload them.

**Fix:** quit and restart the console. `reload!` reloads app code but not initializers.

## Two `Anthropic` configurations diverge

**Symptom:** `Anthropic.configuration.uri_base` shows the gateway URL, but `client.instance_variable_get(:@uri_base)` shows something else (or vice versa), and you don't know which the gem is using.

**Cause:** mixing module-level and constructor-level config. The gem v0.4 reads from module-level config at request time and ignores constructor `uri_base`, even though the latter sets the instance variable.

**Fix:** delete the constructor `uri_base:` and only configure at module level. `Anthropic::Client.new` should be called with no kwargs (the configuration block sets everything). This avoids the confusion entirely.
