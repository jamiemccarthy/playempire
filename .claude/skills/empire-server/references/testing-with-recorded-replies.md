# Testing with recorded Empire replies

A spec that talks to Empire through `EmpireGateway` should answer from what a
real Empire server and the real gateway said, not from a reply written by
hand. A hand-written reply holds what the author believed Empire prints. The
belief is easy to get wrong, and the spec then checks the code against it and
passes. `GameStatusRefresher` sent `xdump game` with no `*` for weeks: Empire
stopped to ask `game(s)? `, the game clock never filled in, and the spec stayed
green because its stub answered as if the `*` had been sent (#83). Recording
that spec reproduced the production failure on the first run.

## How it works

`spec/support/empire_replies.rb` defines `EmpireReplies`. A spec calls it
before anything reaches Empire:

```ruby
it "saves the turn and next update time Empire reports" do
  EmpireReplies.use(self, "game_status_refresher/reads_turn_and_next_update")

  expect(described_class.new(game).call).to be(true)
  ...
end
```

**Normally (CI, and every ordinary local run)** it stubs every `EmpireGateway`
method that reaches the gateway, and answers from
`spec/fixtures/empire/replies/<name>.json`, in order:

- each call must match the next recorded call: the same method, and the same
  arguments apart from the game name, session id and password;
- it gets back the recorded result, or the recorded error is raised
  (`EmpireGateway::AwaitingAnswer`, `SanctuaryBlocked` and so on);
- a call that doesn't match fails the example with `EmpireReplies::Mismatch`,
  naming both calls; so does a recorded call the spec never made.

So when the code changes what it sends, the spec fails until the recording is
made again. It can't keep passing on replies to commands nobody sends any more.

**With `EMPIRE_RECORD=1`** the calls go to a real game instead, and the file is
rewritten from what came back:

```bash
EMPIRE_RECORD=1 bundle exec rake rspec:claude ARGS="spec/services/game_status_refresher_spec.rb"
```

The first recording in a run starts `EmpireReplies::LiveWorld`
(`spec/support/empire_replies/live_world.rb`):

- a game container from the development image, its world built by the same
  `GameContainers::Docker` calls `GameProvisioner` makes (fairland, a 128×64
  world with 30 capitals, updates 600 minutes apart, so none runs unless
  forced). The
  container's game id is 9900 or above, so its name and port can't collide
  with a development game's;
- the real gateway code (`Empire::Registry` behind `Empire::API`) served by
  Puma on a free local port inside the spec process, with a stand-in for
  `Empire::RailsClient` that answers endpoint lookups with that container and
  keeps the output the gateway posts;
- `EMPIRE_GATEWAY_URL` and `EMPIRE_GATEWAY_SECRET` pointed at it while a
  recording runs, so `EmpireGateway` itself makes the HTTP calls.

It needs Docker and the development images (`GameContainers::Docker::DEV_IMAGE`
and `DEV_TOOLS_IMAGE`). It doesn't need `bin/dev`, the development database, or
the dev gateway. The container and its volumes are removed when the run ends.
On the development Mac a world took under two seconds to build and start (checked
2026-10-29). One world serves the whole run, so a
country one spec creates is still there for the next. Give each example a
country of its own name (a fresh capital), so its recording doesn't depend on
what ran before it, and keep a file's examples under 30 countries in all.

The world uses food (Empire's `NOFOOD 0`). A recording that needs other game
options asks for them with `world:`, merged over `LiveWorld::WORLD`, and a
second world is built with them for the rest of the run:

```ruby
EmpireReplies.use(self, "starvation_read_job/no_food_game", world: { uses_food: false }) do |world|
  world.country("Unfed", "break")
end
```

The recording saves those options, and a replay that asks for different ones
fails with `EmpireReplies::Mismatch` until it is re-recorded.

## Countries, passwords and setup

The spec's factories have their own country names and passwords, and the
recording world doesn't know them. While recording:

- opening a **deity** session uses the world's deity password;
- opening a **country** session creates that country on the next free capital
  the first time its name is seen (`add` and `newcap` as the deity), then logs
  in with the password the world gave it. Name the factory country whatever
  the spec needs.

`EmpireReplies.use` first removes every stub the spec had already put on
`EmpireGateway`, such as an `allow(EmpireGateway).to receive(:open_session)`
in a shared `before`. The recording is then the only thing answering, and a
recording run reaches the real methods rather than those stubs. Examples in
the same file that don't call `use` keep their stubs.

Empire numbers each country by its capital, in the order the run creates
them, so the numbers differ between recordings. A spec whose code reads them
(headlines and relations name countries by number) asks the recording for
them and numbers its own rows to match:

```ruby
replies = EmpireReplies.use(self, "news_relations/declares_war") do |world|
  world.country("Warmonger", "break")
  world.country("Target", "break")
  world.country("Warmonger", "declare war Target")
end
FactoryBot.create(:country, game: game, user: user, name: "Warmonger",
                            number: replies.country_number("Warmonger"))
```

While recording, `country_number` asks the world (adding the country if it
isn't there yet) and saves the answer in the file's `countries`; on replay it
reads it back. Create those rows inside the example, after `use`, so a
`let!` row's number can't collide with one the world hands out.

A spec that renames a country (the deity's `edit c <n> n <name>`) tells the
world first, in the setup block, so a session opened under the new name logs
in as that country rather than adding a new one:
`world.also_known_as("New Renamee", "Renamee")`.

A spec that needs the world in some state first passes a block. It runs only
while recording, before the spec's calls, and isn't recorded:

```ruby
EmpireReplies.use(self, "maps/after_break") do |world|
  world.country("Freedonia", "break")   # creates Freedonia, then runs `break` as it
  world.deity("force")                  # deity commands, e.g. start an update now
end
```

Deity commands take absolute coordinates, so a setup line that acts on a
country's land asks the world where its capital is: `world.capital("Name")`
gives `"x,y"`. The deity builds anything in any sector, with no materials or
harbor, for the sector's owner, so this gives a country ships:

```ruby
world.deity("build ship #{world.capital("NationFleets")} fb")
```

`force` only starts the update, which the server then runs on its own thread,
so a spec that needs the world after an update has to wait for it, for example
by polling `xdump game *` until the turn moves.

## Commands a player types

A player's line doesn't come back in the reply to `send_line`. The gateway
posts Empire's output to Rails afterwards (`/internal/games/…/output`), as
separate requests. A request spec that sends lines through `PlaysController`
calls `deliver_gateway_posts` on the recording after each line:

```ruby
replies = EmpireReplies.use(self, "empire_commands/move_step_by_step") { |world| world.country("MoveSteps", "break") }
# sign in as the user who plays MoveSteps, then:
post game_play_input_path(game), params: { command: { line: "move" } },
                                 headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
replies.deliver_gateway_posts
```

While recording, it waits until the session is back at a prompt (a command
prompt, or the next question), saves what the gateway posted since the last
delivery as a step in the recording, and posts it to
`Internal::EmpireOutputsController`. On replay it posts the saved step. Either
way the output goes through the same controller, broadcasts and journal the
gateway's posts reach in production, so the spec checks what the player's
page would be sent. `spec/requests/empire_commands_spec.rb` does this for
common commands, given whole and answered one question at a time, and for
command lines with unusual characters. Its helpers read the broadcast
transcript, the status line and the open question.

Send the turbo-stream `Accept` header, as the page's form does: without it a
refused line takes the HTML path and redirects.

Player coordinates are relative to the country's capital, so 0,0 is always
the capital, and a new country also holds the sanctuary sector at 2,0.

## What a recording holds

```json
{
  "image": "empserver:4.4.1",
  "countries": { "Warmonger": 2, "Target": 3 },
  "calls": [
    { "method": "open_session", "arguments": { "country": "POGO", "deity": true }, "result": { "id": "…" } },
    { "method": "run_command", "arguments": { "line": "xdump game *" }, "result": { "lines": [ … ], "prompt": { … } } },
    { "method": "run_command", "arguments": { "line": "xdump updates" },
      "error": { "class": "EmpireGateway::AwaitingAnswer", "message": "…" } },
    { "method": "gateway_posts",
      "posts": [ { "game": "alpha", "country": "MoveSteps", "output": { "kind": "batch", "lines": [ … ], "prompt": { … } } } ] }
  ]
}
```

A `gateway_posts` step holds what the gateway posted to Rails between two
deliveries, in the shape `Empire::RailsClient` posts it.

Recordings are committed. Read the diff when one is re-recorded: a change in
what Empire printed is worth noticing before you accept it.

## Writing assertions against a recording

- **Assert what the code did with the reply, not the reply itself.** The world
  is random (fairland picks a new seed each run unless given `-R`), and the turn,
  the timestamps and the coordinates change on every recording. Assert that a
  turn was saved and is an Integer, not that it is 1. Where a value matters,
  check its shape on the page (`Money` is a delimited number above zero), not
  a copy of the recorded value. Don't read the recording file from inside the
  example: a recording run writes it only after the example ends, so the spec
  would read the previous recording, or none.
- **Times in a recording are fixed.** A recorded "next update" is in the past
  by the time the spec replays it, so don't compare it to now.
- **A recording records failures too.** The file is written even when the
  example fails, because what Empire said is what it said, and replaying it is
  how the failure gets fixed. Fix the code, record again, and check the run is
  green.

## What a replay doesn't test

On replay the gateway isn't running: its answers are frozen in the file. A
change to the gateway (what it refuses, intercepts, or how it shapes a batch)
shows up only when the recording is made again, so cover gateway behavior in
`spec/gateway/` as well, and re-record the Rails specs that depend on it. The
redirection screen is an example: `spec/gateway/session_spec.rb` checks which
lines it refuses, and `empire_commands_spec.rb` records what a player sees.

## When a hand-written stub is still right

- Behavior that doesn't depend on what Empire prints: "closes the session even
  when reading fails", "returns false when the gateway is down". Stub
  `EmpireGateway` to raise, or stub the app's own collaborator
  (`DeitySession.open`), as before.
- Specs below the gateway's HTTP face (`spec/gateway/`) already replay real
  server text: `ScriptedConnection` and `FixtureXdumpRunner` with
  `spec/fixtures/empire/xdump/`, which was captured from a dev server. The
  tables that would hold Empire's own text or figures (`sect_chr`, `ship_chr`,
  `news_chr`, `page_headings`) are made up in the same layout. Don't replace
  them with captures, and don't record a command whose output is mostly
  Empire's text, such as `version`, `info` or `show` (D-2).

Check that a new recorded spec can fail. Break the code the smallest way the
spec claims to catch (send `xdump game` instead of `xdump game *`, or skip a
call), and run it without `EMPIRE_RECORD`. The `Mismatch` should name the call
you changed. Then put the code back (the `rails-testing` skill, § "A spec that
has only ever passed has proved nothing yet").
