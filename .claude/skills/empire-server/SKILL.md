---
name: empire-server
description: >
  How the Empire game server works, and how the gateway process talks to it — the
  command table and its permission bits, command abbreviation, the wire protocol,
  multi-line input, country names and passwords, mailboxes, and which commands
  reach the container's filesystem. Load when touching anything in `gateway/`,
  when adding or refusing an Empire command, when debugging a session that hangs
  or logs in wrong, when reading empserver C source, or when a question involves
  `xdump`, `telegram`, `announce`, `execute`, deity commands, BTUs, or a country's
  Empire password. Carries a glossary of Empire's terms of art, player-side and
  programmer-side, for when a word like ETU, p.e., che, realm, `natid` or
  `CANT_HAPPEN` needs decoding. Also load it when writing a spec for code that
  calls `EmpireGateway`, which answers from replies recorded from a real game
  (`EmpireReplies`, `EMPIRE_RECORD=1`). Covers the Rails-to-gateway boundary and
  everything below it; for the Rails half see the app's own code and CLAUDE.md.
---

# The Empire server, and talking to it

Empire is a 1970s real-time multiplayer strategy game. This deployment runs
**Wolfpack Empire 4.4.1**, vendored in a separate checkout
(`empserver-docker`, a sibling of this repo) and run from
`ghcr.io/jamiemccarthy/empserver`, one container per game. Rails asks the
game-containers service to create and run them (`ContainerManager`, D-20).
The C source is the authority on every question in this skill. **Read it
rather than guessing** — it is small, plain, and easy to grep, and almost
every surprising behavior is one function call deep.

Some of its player-facing text has been reworded there. Before editing any upstream wording (server messages, help pages, docs),
read D-80 for what may be changed and what stays as written, and D-79 for
the tone about enslavement and nuclear attack.

## The three processes

```
browser ──HTTP──▶ Rails ──HTTP/JSON──▶ gateway ──TCP 6665──▶ empserver
                          (shared secret)      (Empire's line protocol)
```

- **empserver** holds all game state, in flat files in its data directory. It is
  the only thing that decides whether a command is legal.
- **the gateway** (`gateway/lib/empire/`, run by `bin/gateway`) is the only
  thing in the system that speaks Empire's protocol. It holds one long-lived
  logged-in session per playing country, each with its own reading thread, and
  turns output into JSON it posts back to Rails.
- **Rails** never opens a socket to Empire.

**Port 6665 is never published to the host.** Country passwords cross that
connection in clear text, and so does everything else.

## How a command is dispatched

`dispatch()` (`src/lib/player/dispatch.c`) is thirty lines and worth reading in
full. The order of events matters:

1. **Match.** `comtch(player->argp[0], player_coms, player->nstat)`
   (`src/lib/subs/comtch.c`) walks the command table looking for one whose
   permission bits the player holds. A command the player lacks bits for is
   **skipped during matching** — it comes back as `"foo" is not a legal
   command`, indistinguishable from a typo. This is why the gateway does not
   need to block deity commands: they are already invisible.
2. **Charge.** BTUs (Bureaucratic Time Units, Empire's rationing currency) are
   deducted, unless `player->god || opt_BLITZ`.
3. **Run.** The command returns `RET_OK`, `RET_FAIL`, or `RET_SYN`. `RET_SYN`
   prints `Usage: ` followed by the command's own `c_form` string, which is how
   callers detect a rejected command without parsing prose.

Empire's own economy is therefore the rate limiter for most of play. The
commands that cost 0 BTUs are the ones with no natural brake — see
`references/commands.md`.

## Five things that will bite you

**`C_MOD` is not an authorization flag.** `include/com.h` says so in a comment:
it only stops print functions blocking, and a command without it can still
change anything. Never read the command table as though `C_MOD`
means "this one writes".

**A country's name is its login credential.** `natbyname`
(`src/lib/player/nat.c:39`) resolves a country by exact `strcmp` on its name.
There is no path that accepts a number. Rename a country and nothing can log in
as it until the name on both sides agrees again.

**The "representative" field is the password.** `nat_pnam`
(`include/nat.h:96`) is compared with `strcmp` at `src/lib/player/nat.c:62`. It
is stored in the clear, and `change` even prints "(note: these are stored in
plain text.)" before writing it. Consequences: never dump the `nat` table, never
read an `empdump` export, and keep `keep_journal 0` — journalling records every
input line verbatim, `pass` included.

**Two commands are answered by the client, not the server.** `execute` and
output redirection (`>` and `|`) ask the *client* to touch a filesystem, so on
this deployment they would reach the gateway's disk. Both are refused in
`gateway/lib/empire/session.rb`. Read `references/protocol.md` before changing
either.

**Commands match by prefix.** `ann` runs `announce` and `x` runs `xdump`, so any
code that recognises a command by name has to match prefixes with a minimum
length, the way `Empire::Interceptions` and `EmpireCommandLimit` both do.

Four more, each detailed in a reference:

- **`opt_BLITZ` is on unless econfig says otherwise.** It is compiled in as 1,
  so every game's econfig has to state it (`references/running-the-server.md`).
- **`xdump` answers by session identity.** The same query returns different
  records, and different columns, to a player and to a deity; sanctuary refuses
  it outright (`references/country-data.md`).
- **`docker pause` makes updates silently skip.** Use stop and start
  (`references/running-the-server.md`).
- **`empdump` cannot run against a live server, and its export and the data
  directory both hold every password in the clear.**

## Reading the command table

`src/lib/player/empmod.c` holds `struct cmndstr player_coms[]` — 183 entries,
usually two lines each: the form string, then the BTU cost, the C function, the
flags and the permission bits. The app's own copy is
`EmpireCommands::CommandTable`, generated from it.

To extract it, flatten the two-line entries first; a regex over the raw file
silently drops entries whose form string contains a brace or a quote.

```bash
awk '/^    \{"/,/\},$/' src/lib/player/empmod.c | tr '\n' ' ' | sed 's/}, /},\n/g'
```

Cross-check whatever you get against `grep -c '^    {"' src/lib/player/empmod.c`
(183). Several commands share a C function — `announce`, `telegram` and `pray`
are all `c_telegram`, distinguished by `player->argp[0]`.

## Where to look next

| Question | Read |
|---|---|
| What a term means — BTU, ETU, p.e., che, realm, `argp`, `CANT_HAPPEN`, `natid` | `references/glossary.md` |
| What a command needs, costs, or reaches; which touch disk; the deity set | `references/commands.md` |
| Line IDs, login handshake, prompts, multi-line input, what the client must answer | `references/protocol.md` |
| The nation record, names, passwords, mailboxes, what `xdump` and `dump` expose, the `map` grid | `references/country-data.md` |
| Update timing, pausing, backups, `empdump`, econfig keys, creating a world and its countries | `references/running-the-server.md` |
| Writing a spec for code that calls `EmpireGateway`: recording real replies instead of writing them by hand | `references/testing-with-recorded-replies.md` |

**Questions asked partway through a command** (the gateway's argument
prompts) are listed by `bin/empire-prompts list`, one per prompt format. They
are Empire's text, so they are generated (`config/empire/prompt_questions.json`,
D-2); `lib/empire_commands/prompt_examples.yml` holds the values that fill in
their blanks to make samples of the exact server text. The play page
explains each one through `EmpireCommands::PromptTranslator`, whose rules are
grouped by the C file that asks. After a server upgrade, run `bin/rails
empire_files:generate`, then `bin/empire-prompts todo`, which lists questions
with no rule or no example values, and examples whose question is gone.
Write a new rule from
the code around the prompt, not from its wording: what an empty or negative
answer does is often not what the words suggest.

The gateway's own source is well commented and is the second-best reference
after the C: `session.rb` for the state machine, `protocol.rb` for the wire
format, `interceptions.rb` for what never reaches the server.
