# The wire protocol, and what a client has to answer

The specification is `doc/clients-howto` in the empserver tree; the numbers are
in `include/proto.h`. The gateway's `Empire::Protocol` already encodes all of
this and is a faithful second reference.

## Line framing

Every line the server sends is a base-36 ID, a space, then text. Base-36 means
ID 10 arrives as the character `a`, not `10`.

| ID | Name | Meaning |
|---|---|---|
| 0 | `C_CMDOK` | a login command succeeded |
| 1 | `C_DATA` | ordinary output |
| 2 | `C_INIT` | first one is the login prompt, second is the protocol version |
| 3 | `C_EXIT` | the session is ending |
| 4 | `C_FLUSH` | an argument prompt — a command is asking a question |
| 5 | `C_NOECHO` | defined, but never sent by the 4.4.1 server |
| 6 | `C_PROMPT` | a command prompt — the server is idle and ready |
| 7 | `C_ABORT` | the command was interrupted |
| 8 | `C_REDIR` | **write this command's output to a file** |
| 9 | `C_PIPE` | **pipe this command's output to a shell command** |
| 10 | `C_CMDERR` | a login command failed |
| 11 | `C_BADCMD` | a login command was malformed |
| 12 | `C_EXECUTE` | **send the contents of a file** |
| 13 | `C_FLASH` | an asynchronous message |
| 14 | `C_INFORM` | the unread telegram count changed |

An unknown ID is not an error: `doc/clients-howto` says to treat it as ordinary
output, which is what `Protocol::Line#kind` does.

## The three lines a client must answer itself

The bolded three above are requests aimed at the *client's* machine, not the
server's. On this deployment that machine is the gateway container.

- **`C_EXECUTE`** — the server has seen `execute <something>` and wants the
  client to read that file and stream it back, ending with `ctld`.
  `doc/clients-howto` leaves what the text means entirely to the client, so
  the path is meaningless unless the client puts it there. The
  gateway honours only paths registered in `batch_files`, which is empty by
  default, and answers anything else with an interrupt. Sending `ctld` instead
  would look to the server like a complete, empty batch file that worked.
- **`C_REDIR` / `C_PIPE`** — refused the same way. `C_REDIR`'s text starts
  with `>`, optionally `>>` (append) or `>!` (overwrite); `C_PIPE`'s starts
  with `|` and the rest is a shell command. Both apply to a single command,
  until the next `C_PROMPT`.

  By `doc/clients-howto`, the server looks for redirection in command lines and
  never in answers to its questions, and a client that sends ahead without
  waiting for prompts can't tell which it is sending. The gateway tracks which prompt is outstanding, so it
  *can* distinguish, and screens outgoing **command lines only** for `>` and
  `|`. Do not widen that screen to argument lines: a telegram body legitimately
  contains `>`, and the server already defuses it — `getele` rewrites a leading
  `>` to `?` to stop a message forging a quoted header.

  The reference client, `empire-client`, is more defensive: it is ready for the
  server to act on a redirection in any line, whether or not it does. A client
  that runs a pipe rather than refusing it must also check that the command it
  got back is the one it sent. Refusing outright avoids that.

## Highlighting and text

Once `options utf-8` has been negotiated, highlighted runs are wrapped in
shift-out (`\x0e`) and shift-in (`\x0f`). **Before** that negotiation the
session is ASCII, where the high bit of a text byte carries highlighting
instead — which also means the byte stream is not valid UTF-8. This is why
`options utf-8` must precede `play` in the handshake.

Tabs are real tab stops (width 8), not a fixed number of spaces. The bell
character (7) can be dropped.

With `options utf-8` sent first, a whole session contained no byte above
`0x7f`: a sector map came back as `... 0  \x0ec\x0f       0  ...`, so
translation is a two-state machine (inside or outside a highlighted run).

## Logging in

A separate, tiny command table, `login_coms[]` in `src/lib/player/login.c`:

```
client <client-id>          identify the client software
coun <country>              name the country (exact strcmp; see country-data.md)
pass <password>             the "representative" field
user <name>                 records a user id for this session
options <option>=<value>    utf-8 negotiation
play [user [country [pass]]] begin the session
kill                        evict the country's other connection
sanc                        list countries in sanctuary (BLITZ games only;
                            otherwise answers "Command not found")
quit
```

The gateway sends `client`, `options utf-8`, `coun`, `pass`, then `play`
(`Session#login`). The country name goes in double quotes, which `parse()`
strips, so a name with a space stays one argument. Each returns `C_CMDOK` or `C_CMDERR`.

A successful handshake, line by line (the text after each ID is the server's):

```
<- 2 Empire server ready              C_INIT, the login prompt
-> client <id>                        <- 0 talking to <id>
-> options utf-8                      <- 0 Accepted
-> coun "<country>"                   <- 0 country name <country>
-> pass <password>                    <- 0 password ok
-> play                               <- 2 2   (C_INIT again: protocol version 2)
```

A second `play` for a country that already has a connection is refused with
`3 country in use by @<address>` (`C_EXIT`). `coun` with a number fails with
"country N does not exist" even when country N exists.

On a bad password the server replies "password bad, logging entry" **and writes
the attempted password to its own log** — so that log file is a secret too.
Never interpolate a password into an error message.

## Prompts, and the one-line-at-a-time rule

A session is always in one of three states, which the gateway tracks as
`awaiting`:

- **`C_PROMPT` → `:command`.** The text is minutes-used and BTUs-left in
  decimal; ignore anything after a further space. The server is ready for a
  command.
- **`C_FLUSH` → `:argument`.** A command is *still running* and is asking a
  question. The text is the question. The next line sent is the answer, not a
  command.
- **neither → busy.** The command is running and the server is not reading.
  Sending a line now means it will be read as the answer to a question that
  has not been asked yet. The gateway refuses to send in this state.

**A batch of output ends at a prompt, not at a newline.** Output arrives as
`C_DATA` lines with no marker for where one command's output stops; the prompt
is the marker. That is why `Session` accumulates lines and delivers them only
when a prompt arrives.

**An update can kill a command between its question and your answer.** The
update thread aborts in-flight commands (`update_run`, `src/server/update.c`),
and `doc/clients-howto` says whether the argument prompt consumed a line "is
unpredictable". After an update, trust only the next `C_PROMPT`; do not try to
work out which line was consumed.

Two wire words end input:

- `ctld` — end of input. At a command prompt it ends the session; at an
  argument prompt it aborts the running command; inside a batch file it marks
  the end of the file.
- `aborted` — an interrupt, the equivalent of Ctrl-C.

## Multi-line input

Several commands read many lines before they finish. `getele`
(`src/lib/subs/getele.c`), used by `telegram`, `announce` and `pray`, prompts
repeatedly and collects up to `MAXTELSIZE` (1024) bytes:

- a lone `.` ends the message
- `~q` aborts, `~u` deletes the last line, `~p` prints what has been written
- a line starting with `>` has its first character replaced with `?`, to stop
  a message forging a quoted header

Every one of those lines arrives at the client as a separate argument prompt
and is sent back as a separate line. **A body line is prose, not a command** —
anything that inspects the first word of player input has to check `awaiting`
first, or it will read "wall" in the middle of a telegram as the `wall`
command.

`getstarg` (`src/lib/subs/getstarg.c`) is the single-argument version: it uses
an argument already on the command line if there is one, and only prompts when
there is not. So whether a command asks a question at all depends on how many
arguments the player typed.

## Sessions, idling, and one connection per country

Empire allows **one playing connection per country** and refuses a second; the
`kill` login command is the only way to evict the first. The gateway therefore
returns the existing session rather than opening a second one, so two browser
tabs share one connection.

A session dies after `max_idle` minutes (default 15; 5 for visitors,
`src/lib/global/constants.c:73`). The gateway keeps parked sessions alive by
sending `version` — 0 BTUs, output discarded — to every idle session on a
timer. Only a session at a **command** prompt may be sent a keepalive.

Because sessions are held open, Empire's own idea of who is connected and how
long they have been idle stops being true. `players` and `country` report it,
which is why the gateway answers both itself rather than forwarding them.
