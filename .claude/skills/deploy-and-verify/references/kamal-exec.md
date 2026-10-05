# `kamal app exec`: shells, env vars, and aliases

How a command passed to `kamal app exec` actually reaches the container, and
the forms that fail because of it.

## `kamal app exec` and inline env vars: wrap in `sh -c`

`kamal app exec --reuse 'CMD'` ultimately runs `docker exec CONTAINER <argv>`, where `<argv>` is the command after Shellwords-style splitting. `docker exec` does **not** invoke a shell, so a leading `VAR=value` token is not parsed as an env assignment — it's treated as the executable name, and you get:

```
OCI runtime exec failed: exec: "DATABASE_URL=": executable file not found in $PATH
```

This breaks any hook that tries to override an env var inline, e.g. running migrations against an unpooled connection:

```sh
# Broken — DATABASE_URL= is interpreted as the program to exec
bundle exec kamal app exec --reuse 'DATABASE_URL="${VAR:-$DATABASE_URL}" bin/rails db:migrate'
```

Wrap the command in `sh -c` so a shell inside the container does the assignment and variable expansion:

```sh
bundle exec kamal app exec --reuse 'sh -c '\''DATABASE_URL="${VAR:-$DATABASE_URL}" bin/rails db:migrate'\'''
```

The expansion of `$VAR` happens inside the container, where the env var is defined — not on the deploy host. The same pattern applies to pre-deploy and post-deploy hooks in `.kamal/hooks/`.

**The `-e` flag is not a shortcut past this.** `kamal app exec -e NAME:value` becomes `docker exec --env NAME=value`. What it cannot reach is the container's own environment. `Kamal::Utils.escape_shell_value` escapes a bare `$VAR` but deliberately leaves `${VAR}` alone, so the braced form is expanded by a shell **on the VM** before `docker exec` runs, and the unbraced form arrives as those literal characters. Checked against a live host: `-e 'SLEEP:${PWD}'` reports `/root`, the VM's working directory, where the container's own is `/rails`; `-e 'SLEEP:$RAILS_ENV'` reports the literal string `$RAILS_ENV`. So `-e` is for constants, and the `DATABASE_URL` example above has to stay on `sh -c`.

It also parses in a way that eats the command. `--env` takes a Thor hash, and Thor keeps consuming following words for as long as each one contains a colon — which a quoted Rails or rake command almost always does:

```sh
# Fails: 'bundle exec rake some:task' is swallowed into the hash, leaving no command
bundle exec kamal app exec --reuse -e SLEEP:15 'bundle exec rake some:task'
#   ArgumentError: No command provided. You must specify a command to execute.
```

`--` before the command makes it worse, not better: Thor stops parsing options there and then consumes the next word whatever it contains. Put the flag **after** the command, which parses correctly and keeps the quoting used everywhere else here:

```sh
bundle exec kamal app exec --reuse 'bundle exec rake some:task' -e SLEEP:15
```

(Leaving the command unquoted also works, because its first word — `bundle`, `bin/rails` — has no colon in it.)

Better still is to need no variable at all: give the rake task a default, and plain `kamal app exec --reuse 'bundle exec rake some:task'` is the whole command. Every form above was run against Kamal 2.12.0 / Thor 1.5.0 and a live deployment in 2026-08.

## Aliases can't take arguments

If you need to add a `runner` shortcut, don't do it as an alias. Kamal
joins an alias to its arguments with a plain space, so
`kamal runner 'puts 1'` expands to `bin/rails runner puts 1` and exits 0
having run `puts` with no arguments. Aliases only work for commands that
take no further arguments.
