# Diagnostic tests for the LLM + CF Gateway path

The point of these tests is to **bisect** — to work out whether a failure is on
the Cloudflare side (gateway config, auth token, BYOK alias, Provider Key) or
on the Ruby side (base URL, headers, auth-header suppression). Run the curl
test first; it takes the client gem out of the picture entirely.

The curl half below is client-independent and stays correct forever. The Ruby
console half was written against `ruby-anthropic` v0.4, which the base repo no
longer ships — read it for the *shape* of each check and translate to whatever
client this project chose.

## Curl bisection

This is the canonical isolation test. It uses *only* the env vars and the CF gateway — no client gem, no Rails, no initializer. If this passes, every failure you're seeing is in the Ruby layer. If this fails, your CF-side configuration (auth token, alias, Provider Key, or Authenticated Gateway toggle) is the problem.

```bash
source .env  # or otherwise ensure the four env vars are exported

curl -i \
  "https://gateway.ai.cloudflare.com/v1/${CLOUDFLARE_ACCOUNT_ID}/${CLOUDFLARE_GATEWAY_ID}/anthropic/v1/messages" \
  -H "cf-aig-authorization: Bearer ${CF_AIG_TOKEN}" \
  -H "cf-aig-byok-alias: ${CF_AIG_BYOK_ALIAS}" \
  -H "anthropic-version: 2023-06-01" \
  -H "Content-Type: application/json" \
  -d '{"model":"claude-sonnet-4-6","max_tokens":16,"messages":[{"role":"user","content":"Reply with the single word: pong"}]}'
```

**Note: no `x-api-key` header.** That's the whole point — we're verifying that BYOK substitution is working without any client-side Anthropic key.

### Reading the response

**HTTP/2 200** with a JSON body containing `"content":[{"type":"text","text":"pong"}]` and CF response headers like `cf-ray`, `cf-aig-cache-status`, `cf-aig-event-id`, `cf-aig-log-id`:

The CF side is fully working. Any failure in `bundle exec rails c` is in the Ruby layer — most commonly `x-api-key` not being suppressed, or `uri_base` being set on the constructor instead of via `Anthropic.configure`. See `troubleshooting.md`.

**401 with body `{"error":{"message":"x-api-key header is required"}}`** and CF response headers present:

The gateway accepted us but didn't substitute the BYOK key. Confirm in the dashboard that:
- A Provider Key for Anthropic exists under the gateway's Integrations page
- Its alias matches `CF_AIG_BYOK_ALIAS` exactly (case sensitive)
- Authenticated Gateway is enabled in the gateway's Settings

**401 with no Anthropic body** (just CF returning a CF-shaped error, no `request_id` like `req_011...`):

The gateway auth token is wrong or missing. Confirm `CF_AIG_TOKEN` is the value created via the gateway's Settings → "Create authentication token" (a `cfut_...` value), not an account-level CF API token and not an Anthropic key.

**No `cf-ray` in response, request times out, or DNS failure**:

You're not reaching CF at all. Check connectivity and the URL itself.

## Rails console smoke test

Once curl passes, verify the Ruby layer end-to-end. **Restart `bundle exec rails c` first** if you've edited the initializer recently — initializers don't reload.

### Configuration sanity

Three things to confirm, whatever the client: the base URL the client will
actually use at request time, that no auth header is being sent, and that the
two `cf-aig-*` headers are present.

**Read the config the client consults at request time, not a connection object.**
Many Ruby HTTP clients build a fresh connection per request, so an inspected
connection's URL prefix reflects nothing about where requests go — in
`ruby-anthropic` v0.4 it stringified to `"http:/"` regardless. A client that
holds a persistent connection is the exception, not the rule. When in doubt,
skip introspection entirely and make a real call, then check the Cloudflare log
(below) for whether it arrived and what headers came with it. That's ground
truth; everything else is inference.

The commands below are the `ruby-anthropic` v0.4 form of those three checks,
kept as a worked example:

```ruby
# Module-level config — what the gem actually reads at request time.
Anthropic.configuration.uri_base
# => expect: ".../anthropic/" (trailing slash)
Anthropic.configuration.access_token
# => expect: "byok" (placeholder)

# The headers being sent (instantiate a client first to read its merged headers).
Anthropic::Client.new.instance_variable_get(:@extra_headers)
# => expect:
# {"cf-aig-authorization" => "Bearer cfut_...",
#  "cf-aig-byok-alias" => "<your alias>",
#  "x-api-key" => nil}
```

### The ping

```ruby
Anthropic::Client.new.messages(parameters: {
  model: "claude-sonnet-4-6",
  max_tokens: 64,
  messages: [{ role: "user", content: "Reply with the single word: pong" }]
})
```

**Expected response shape:**

```ruby
=> {"model" => "claude-sonnet-4-5-20250929",
 "id" => "msg_...",
 "type" => "message",
 "role" => "assistant",
 "content" => [{"type" => "text", "text" => "pong"}],
 "stop_reason" => "end_turn",
 ...
 "usage" => {"input_tokens" => 15, ..., "output_tokens" => 5, ...}}
```

The dashboard logs view for this gateway (Cloudflare → AI Gateway → your gateway → Logs) should show a new entry within seconds of the call, with the request payload, the upstream response, and `cf-aig-*` annotation headers.

**If this fails after curl succeeded**, it's a Ruby-side issue — match the Faraday error string against `troubleshooting.md`.

### End-to-end via your app code

Once the ping works, exercise the actual code path — whatever wrapper or job in your app issues `messages` calls. If the simple `messages` ping above worked but the app code fails, the failure is in your prompt assembly, tool definitions, or response parsing — not the gateway path.

## Looking for trouble in the CF logs view

Every request that reaches CF (whether it succeeds, errors at CF, or errors at Anthropic) gets a log entry in the gateway's Logs view in the Cloudflare dashboard.

Each entry shows:
- The exact request payload CF received
- The exact request CF forwarded upstream (after BYOK substitution and any header rewrites)
- The exact response Anthropic returned
- `cf-aig-*` annotations: cache status, event ID, log ID, step number, alias resolution

This is the single best surface for debugging the upstream path. If you're seeing a failure in `rails c` and you don't see a corresponding log entry here, the request never reached CF — which means the bug is in `uri_base` or DNS, not in CF config. Conversely, if the log entry shows CF forwarded a request without `x-api-key`, that's BYOK working as expected; a forward *with* `x-api-key: byok` (or any client-side value) means the suppression broke.

## What to do when the client gem updates

The mechanism for setting a base URL and suppressing an auth header is exactly
the kind of internal detail that shifts between releases, and both official
provider SDKs release very frequently. After any update to the client gem,
re-run the curl test (client-independent, always valid) and then one real call,
and confirm in the Cloudflare log that the request still arrived **without** an
auth header of its own. Silent BYOK breakage looks like a provider
authentication error, which reads as "bad key" rather than "gem changed."

If a header override stops working, a request middleware that deletes the
header on the way out is the durable fallback — sketched in
`troubleshooting.md` § "Anthropic says invalid x-api-key".
