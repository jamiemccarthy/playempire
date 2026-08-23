# Countries: names, passwords, mailboxes, and what is visible

## The nation record

`struct natstr`, `include/nat.h`. The fields that matter outside the game:

```c
enum nat_status nat_stat;    /* see the status table below */
int nat_flags;               /* six player toggles, plus NF_SACKED */
char nat_cnam[20];           /* country name  -- the login credential */
char nat_pnam[20];           /* "representative" -- the password, in the clear */
char nat_hostaddr[46];       /* host address of last user */
char nat_userid[32];         /* user id of last user, may be empty */
short nat_btu;               /* Bureaucratic Time Units remaining */
int nat_money;
```

Country **0** is the deity, conventionally named POGO. Players are 1 upward, to
`MAXNOC`, which is fixed at 99 — `configure.ac` hardcodes it with the comment
"Can't be bothered to make MAXNOC configurable right now".

## Status

`enum nat_status` (`include/nat.h:48`) — the comment warns that the order is
load-bearing, because inequality comparisons and array initializers depend on
it.

| Status | Meaning |
|---|---|
| `STAT_UNUSED` | slot never filled |
| `STAT_NEW` | created by `add`, not yet playing |
| `STAT_VIS` | visitor |
| `STAT_SANCT` | in sanctuary — protected, and cannot attack |
| `STAT_ACTIVE` | sanctuary broken, playing normally |
| `STAT_GOD` | deity |

The six flags a player can set with `toggle` are `NF_INFORM`, `NF_FLASH`,
`NF_BEEP`, `NF_COASTWATCH`, `NF_SONAR` and `NF_TECHLISTS` (`include/nat.h:239`).
`NF_SACKED` is in the same field but is game state, not a preference.

Status drives the permission bits; see `references/commands.md`. Note the
asymmetry that a `STAT_NEW` country skips the cost and confirmation in
`change country`, which only guards `STAT_ACTIVE`.

## The name is the credential

`natbyname` (`src/lib/player/nat.c:39`) walks the nation file comparing
`nat_cnam` with `strcmp`. There is no code path that looks a country up by
number at login. The `coun` login command takes the name and nothing else.

`check_nat_name` (`src/lib/subs/natsub.c:41`) is Empire's own validation. It
refuses a name that is 20 characters or longer, contains a control character,
is entirely blank, or duplicates **any** existing country — including country
0. A uniqueness check that only looks at player countries will miss the deity.

A name is also split off a command line as one argument, so a name containing a
space arrives as two arguments and the command misreads it.

## The password is the "representative" field

`nat_pnam`, compared at `src/lib/player/nat.c:62`:

```c
if (strcmp(np->nat_pnam, pass) == 0)
```

Nineteen usable characters. Stored in the clear — `change` prints "(note: these
are stored in plain text.)" before writing it.

Three places a password appears on the wire, each recognisable by position, and
each redacted or withheld by the gateway's trace:

```
pass <password>                        the login handshake
add <number> <name> <password> p       creating a country (deity)
edit c <selector> ... r <value>        setting one (deity)
```

`edit c <n>` with no key prints the **whole** nation record, including
`Representative <r>: ...` (`src/lib/commands/edit.c:231`), so its output is
discarded by the gateway rather than redacted — redaction would have to know
the server's exact wording, which is the server's to change.

Standing rules that follow: never dump the `nat` table, never read an
`empdump` export (as deity it contains every password), keep `keep_journal 0`,
and never publish port 6665.

## What a player can see: selectors

`src/lib/common/nsc.c` defines a table of *selectors* per record type — named
fields usable in `xdump`, in `dump`, and in conditions like
`census * ?owner=3`. Two flags gate them:

- **`NSC_DEITY`** — deity only.
- **`CA_DUMP_NONE`** — never included in a dump.

Countries have two selector tables. `cou_ca[]` is the **owner's** view;
`nat_ca[]` is the **public** view, derived from it at startup
(`nsc.c:818`) by setting `NSC_DEITY` on everything except `cnum`, `timestamp`,
and the selectors already marked `CA_DUMP_NONE`.

The password entry (`passwd`) carries both flags in both tables.

Enforcement is in three places, and all three check the same flag:

- `xdump.c:245` and `:290` skip `NSC_DEITY` fields unless `xd->divine`, which
  is only true for `STAT_GOD` (`xdump.c:98`).
- `nstr.c:455` refuses a deity-only selector in a condition or a `dump` field
  list.

So `xdump` and `dump` cannot leak a password or another country's private
fields to a player, even though `xdump` itself requires no permission bits.
`c_xdump` additionally refuses game-state and view tables outright unless the
caller is `STAT_ACTIVE` or a deity.

`nation` (`src/lib/commands/nati.c`) refuses a report on another country unless
the caller is a deity. `players` (`src/lib/commands/play.c`) prints a session's
address only for the caller's own session or for a deity, and shows non-allied
countries not at all.

## Mailboxes

Telegrams and announcements are flat files, not database rows.

- One mailbox per country: `mailbox()` (`src/lib/common/mailbox.c:45`) builds
  `<teldir>/tel<country-number>`.
- One shared announcements file, `annfil`.
- `read` opens the caller's own mailbox; only a deity may pass a country
  argument and read someone else's. `wire` reads announcements. Both are the
  same C function, `c_read` (`src/lib/commands/rea.c`), told apart by
  `player->argp[0]`.
- Reading offers to delete: the mailbox is truncated by reopening it for
  writing. Announcements are not deleted, only marked read by advancing the
  country's `nat_annotim`.
- `reject` is how a player blocks announcements or mail from another country.

Because these are files, a telegram sent to a parked session arrives
immediately as `C_INFORM`, and one sent to a country that is not connected
waits in the file. Holding sessions open is what makes the first case the
normal one here.

## Relations

`relations_with(a, b)` is the basis of most visibility checks. The ordering
that matters in practice: `ALLIED` is the strongest, `FRIENDLY` is weaker, and
comparisons are written as `< FRIENDLY` / `!= ALLIED`. `wall` reaches only
`ALLIED` countries; `flash` needs at least `FRIENDLY` or a deity recipient.
