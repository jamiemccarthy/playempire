# Reading production logs in BetterStack

How to query the production logs through the BetterStack MCP tools, and how to
follow one player's actions request by request: what they typed, what they
sent, and what each pane read returned. Learned 2026-11-10 while diagnosing
play-page bugs in the vulcan and prawn games.

## The source and the query shape

- Source: `playempire-production`, id **2684633**. Query it with
  `mcp__betterstack__query`, `source_type: "logs"`, and a template that uses
  `FROM {{source}}` with `dt >= {{start_time}} AND dt < {{end_time}}`.
- Times are UTC. A player reporting in US Eastern is 5 hours behind in winter
  (13:15 EST is 18:15 UTC).
- Each row's whole log line is in the `raw` column as JSON text. Pulling fields
  out with `JSONExtractString(raw, 'message')` mostly returns empty strings,
  because the two kinds of line (below) nest things differently. A regex on
  `raw` works for both:

  ```sql
  SELECT dt,
         extract(raw, '"(?:input|line)":"([^"]*)"') AS typed,
         extract(raw, '"path":"([^"]*)"') AS path
  FROM {{source}}
  WHERE dt >= {{start_time}} AND dt < {{end_time}}
    AND raw LIKE '%/games/prawn/%'
    AND raw LIKE '%"message":"Completed #%'
  ORDER BY dt ASC LIMIT 200
  ```

- Don't select `raw` whole: the first ~400 characters of every row are the
  Docker container labels, so every row looks the same. Use
  `substring(raw, position(raw, '"path"'), 200)` or a regex extract to get at
  the part that matters.
- Keep result sets small. Narrow by game path (`'%/games/<name>/%'`), and
  leave out the noisy endpoints unless you need them: `/command_help` (once per keystroke), and
  `/internal/games/<name>/countries/<country>/output` (the gateway posting
  a player's Empire output; the deity's is never posted).
- To get the shape of a long session first, count per five minutes with
  `countIf(...)` and `GROUP BY toStartOfFiveMinutes(dt)`, then read the
  windows that matter row by row.

## One line per request

Each web request is logged once, by Rails through `rails_semantic_logger`:
`"message":"Completed #<action>"` with `"name":"<Controller>"`. It carries the
controller, action, **params** (including the POST body), status, database
time, and the client address and user agent (`remote_addr`, `user_agent`,
added by `ApplicationController#append_info_to_payload`).

Two requests an open play page makes by itself are logged only when they don't
succeed (`config/initializers/routine_request_logging.rb`): the heartbeat,
`POST /games/<g>/play/seen`, and the fetch after its stream connects,
`GET /games/<g>/play/transcript`.

A request refused by `rate_limit` logs `Filter chain halted …
rate_limiting.rb` and then its Completed line with status 429. Warn lines that
controllers write themselves (`[route-preview] …`, `[news-relations] …`) are
separate rows with their own `message`.

Thruster, the proxy in front of Puma, logs no requests
(`THRUSTER_LOG_REQUESTS: false` in `config/deploy.yml`, set 2026-11-23): each
log line counts against the BetterStack allowance, and Rails' line carries
what Thruster's did. A request answered before any controller runs, such as a
static file or one rack-attack throttles, has no Completed line; rack-attack
writes its own line for a throttle.

## What each play-page request tells you

| Path | Params in the Rails line | What it shows |
|---|---|---|
| `GET /games/<g>/command_help` | `input` | only a manual page for `info` or `help`; command help for what is typed is worked out in the browser, so keystrokes and clicks don't appear in the logs |
| `POST /games/<g>/play/input` | `command.line` | each line sent: a command, or an answer to Empire's question |
| `POST /games/<g>/route_preview` | `from_x`, `from_y`, `to_x`, `to_y`, and `explore` for an explore | a click on a destination for `move`/`explore`; what it put on the line shows only in the next `play/input` row, if the player sent it |
| `POST /internal/games/<g>/countries/<c>/output` | `output.lines[].runs[].text`, `output.prompt`, `output.journal.command` | Empire's reply, word for word, and whether it then asked a question |
| `GET /games/<g>/nation`, `/news_relations`, `/map` | — | pane reads after output; 204 means the pane kept its old content (a question open, or the gateway busy); 429 means the per-country rate limit refused it, and the page reads it again after the `Retry-After` wait |

Whether a page was open, and how many: Action Cable logs `Turbo::StreamsChannel
is streaming from empire:<g>:<c>` when a page connects and `stopped streaming
from` when it goes, under the logger name `ActionCable`. Two starts with no stop
between them usually mean two tabs or windows; after a network drop, the stop
for the old connection can also come later than the new start.

Parameters in `config.filter_parameters` are shown as `[FILTERED]`; nothing
else on these routes is filtered.

## The game servers' and game-containers' own logs

Every container on the VM ships its output, not only Rails. Each row's `raw`
names its container (`extract(raw, '"container_name":"([^"]*)"')`):

| Container | What it logs |
|---|---|
| `playempire-game-<id>` | the game's Empire server (`emp_server`), as plain text in `"message"`: "Update schedule read", "Next update at …", each update's phases ("production update (60 ETUs)", "End update …"), "Missed the update!", deity logins from the gateway ("@172.19.0.4 logged in as country #0"), and `empire-backup ok …` before each update. A refused login's password, and the deity's `add` and `edit` commands in a crash's list of recent commands, are withheld by Vector |
| `playempire-game-containers-<sha>` | the service that runs game containers: one line per request, such as `PUT /games/6/config 204` when the admin page writes a schedule |
| `playempire-web-<sha>` | Rails (above); Thruster only for its own warnings |

The number in `playempire-game-<id>` is the game's id, not its name; the
game's `container_name` (admin game page) gives the mapping. To check that
Empire took a new schedule, look for "Next update at" in the game's container
right after the admin page's `update_schedule` request. To pull the plain-text
lines of the game servers and the game-containers service, without the JSON
rows from Rails:

```sql
SELECT dt, extract(raw, '"container_name":"([^"]*)"') AS c,
       substring(raw, position(raw, '"message":"'), 200) AS line
FROM {{source}}
WHERE dt >= {{start_time}} AND dt < {{end_time}}
  AND raw LIKE '%playempire-game-%'
  AND raw NOT LIKE '%"message":{%'
ORDER BY dt LIMIT 100
```

## Sentry first, but it's usually quiet

Search Sentry too (`mcp__sentry__search_issues`, org `mccarthy-consulting`,
project `playempire`). It only records exceptions. A refused, empty or
fallback response that the app handles itself appears only in BetterStack.
