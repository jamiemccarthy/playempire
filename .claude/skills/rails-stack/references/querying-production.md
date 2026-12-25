# Querying the production database

Read-only SQL against production through Neon's MCP server.

## Making the call

Load the tool's schema before the first call in a session
(`ToolSearch("select:mcp__plugin_neon_neon__run_sql")` for the Neon plugin in
Claude Code). Calling it without the schema is how the argument names come out
wrong.

| Argument | Value |
|---|---|
| `project_id` | `sweet-leaf-37479163` (an identifier, not a credential) |
| `database_name` | `playempire_production`. Left out, the query goes to `neondb`, which is empty, and fails with `relation ... does not exist` |
| `sql` | One statement |
| `max_rows` | 100 unless you raise it (as of 2026-12-16); the answer says `truncated` when it cut rows off |

The server is connected read-only; keep it that way. Anything that changes production data is a rake task
the user runs.

## Getting the query right

- **Look column names up in `db/schema.rb`** instead of guessing. It matches
  production except for migrations not deployed yet:

  ```bash
  sed -n '/create_table "users"/,/^  end/p' db/schema.rb
  ```

- **`round` to a number of decimals needs a numeric:** `round(x::numeric, 2)`.
  Postgres has no two-argument `round` for doubles, which is what
  `percentile_cont` and `corr` return.
- **Don't select personal data.** Count rows in tables that hold addresses or
  names rather than reading them; the answer stays in the transcript.
- **Check for values that mean "no value"** before averaging a column: the
  `ruby-lookups-and-grouping` skill § 8.

## This project's easily mistaken names

| Table | What it calls things |
|---|---|
| `users` | No `email_address` column: `email_address_id` points at `email_addresses`, whose `address` is encrypted. Find one person by `hmac`, computed in a Rails console with `EmailIdentity.hmac`. |
| `countries` | The player is `user_id`, null while nobody holds the country. Empire's own country number is `number`, not `id`. |
| `signup_sessions` | Here `email_address` is plain text. Count these rows; don't select them. |
