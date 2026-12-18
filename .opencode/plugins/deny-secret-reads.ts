// Blocks a bash command that would print a file holding live secret values,
// and a grep tool call that would search one.
//
// The bash matcher is one of two copies of the same matcher, one per editor:
//
//   .claude/hooks/deny-secret-reads.py   Claude Code (a PreToolUse hook)
//   .opencode/plugins/deny-secret-reads.ts   opencode (this file)
//
// They are hand-ported to each other and share no source, so a change to either
// has to be made in both, along with the matching case in both test suites:
//
//   .claude/hooks/test_deny_secret_reads.py
//   .opencode/test/deny-secret-reads.ts
//
// Let them drift and the guard's behavior depends on which editor is open, with
// nothing announcing the difference. The constants below are deliberately
// spelled to read side by side with the Python ones.
//
// The grep check further down has no Python copy, because Claude Code applies
// the Read denials in .claude/settings.json to its own Grep tool. opencode's
// `grep` permission matches only the search regex, so opencode.json cannot
// express a path rule for it.
//
// V2 loads a default export shaped `{ id, setup }`; V1 loads `{ server() }`.
// This file exports both, so the same guard runs in either editor. Both types
// stay behind `import type` (erased), which keeps
// `bun .opencode/test/deny-secret-reads.ts` runnable on a clean checkout with
// no .opencode/node_modules; opencode supplies the modules at load time. That
// is why the export below is an annotated object rather than a call to the
// runtime `Plugin.define`.
import type { Plugin } from "@opencode/plugin"
import type { PluginModule as PluginModuleV1 } from "@opencode-ai/plugin"

// Files whose contents must never reach the transcript. Matched ignoring case,
// because macOS's default filesystem does: `cat .ENV` reads `.env`.
// `.kamal/secrets-common` is deliberately excluded: it is committed and holds
// only NAME=$NAME indirections, so reading it discloses nothing.
const SECRET_PATH =
  /(?:^|[^A-Za-z0-9_.\-])(?:\.kamal\/secrets(?!-common(?![A-Za-z0-9_.\-]))[^\s]*|\.env(?:\.[A-Za-z0-9_\-]+)?(?![A-Za-z0-9_.\-])|config\/master\.key|config\/credentials\/[^\s]*\.key)/i

// Mentions that cannot disclose anything.
const EXAMPLE_FILE = /\.env\.(?:example|sample)/gi
const REDIRECT_TARGET = />>?\s*[^\s;|&<>]+/g

// Verbs that name the file without revealing its contents.
const SAFE_VERBS = [
  "cp", "mv", "rm", "touch", "chmod", "chown", "ls", "stat", "test", "mkdir",
  "git check-ignore", "git ls-files", "git status", "git check-attr",
  "gh secret", "wc",
  "bin/secrets", "./bin/secrets",
]

// Commands that take a heredoc body as text to write or send, never as commands
// to run. Every other heredoc body is read as part of the command: bash, ssh,
// python3.12, `. /dev/stdin` and many more run their body, and no list of
// interpreters is ever complete, so the list kept here is of writers instead.
const HEREDOC_WRITERS = [
  "cat", "tee", "git commit", "git tag", "gh pr", "gh issue", "gh release",
]

// The writers that can put the body in a file, which a later command can run.
const FILE_WRITERS = ["cat", "tee"]

// A command following the heredoc on its own line: `&&`, `;` or `&`, but not the
// `&` in a redirection such as `2>&1` or `&>log`.
const NEXT_COMMAND = /;|(?<![<>])&(?!>)/

// `<<<` is a here-string, not a heredoc, so it starts no body to skip.
const HEREDOC_START = /(?<!<)<<(?!<)-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1/

const MESSAGE = `Blocked: that command names a file holding live secret values.

Printing one puts it in the transcript permanently, and the only remedy
afterwards is rotating the secret. To get what you need:

  bin/secrets names [FILE]           # which names are set
  bin/secrets check NAME [FILE]      # set / empty / length, never the value
  bin/secrets set NAME=VALUE [FILE]  # write a PUBLIC value (DSN, bucket, ID)

FILE defaults to .env; pass .kamal/secrets for the Kamal file.
If a value must actually be used, pass it as "$NAME" without echoing it.
Real secrets are the user's to paste into the file -- ask, don't fetch.`

function splitWords(text: string): string[] {
  const trimmed = text.trim()
  return trimmed === "" ? [] : trimmed.split(/\s+/)
}

function firstWords(text: string, count = 2): string {
  return splitWords(text).slice(0, count).join(" ")
}

function startsWithWriter(text: string): boolean {
  const command = text.trim().replace(/^\(+/, "")
  return HEREDOC_WRITERS.some(w => command === w || command.startsWith(w + " "))
}

// What follows the last `;`, `|` or `&` that is outside quotes.
function lastUnquotedSegment(text: string): string {
  let quote: string | undefined
  let start = 0
  for (let index = 0; index < text.length; index++) {
    const char = text[index]
    if (quote !== undefined) {
      if (char === quote) quote = undefined
    } else if (char === "'" || char === '"') {
      quote = char
    } else if (";|&".includes(char)) {
      start = index + 1
    }
  }
  return text.slice(start)
}

// The command at each level of `$(` still open at the end of `before`. For
// `git commit -m "$(bash -c "$(cat`, the three start with `git commit`,
// `bash -c` and `cat`. `before` can span several lines. Quotes are tracked
// separately inside each `$(`, as the shell does.
function enclosingCommands(before: string): string[] {
  const levels: { start: number; quote?: string; command: boolean }[] = [{ start: 0, command: true }]
  for (let index = 0; index < before.length; index++) {
    const char = before[index]
    const level = levels[levels.length - 1]
    if (level.quote === "'") {
      if (char === "'") level.quote = undefined
    } else if (char === "\\") {
      index++
    } else if (before.startsWith("$(", index)) {
      index++
      levels.push({ start: index + 1, command: true })
    } else if (level.quote !== undefined) {
      if (char === '"') level.quote = undefined
    } else if (char === "'" || char === '"') {
      level.quote = char
    } else if (char === "(") {
      levels.push({ start: index + 1, command: false })
    } else if (char === ")") {
      if (levels.length > 1) levels.pop()
    } else if (char === "#" && (index === 0 || /\s/.test(before[index - 1]))) {
      while (index + 1 < before.length && before[index + 1] !== "\n") index++
    } else if (";|&\n".includes(char)) {
      level.start = index + 1
    }
  }
  return levels.filter(level => level.command).map(level => before.slice(level.start))
}

// Whether the heredoc `match` found on `line` is text for a writer.
//
// The command that takes the heredoc is the innermost before the `<<`: `cat`
// in `git commit -m "$(cat <<EOF`. The one that receives the result is the
// start of the shell segment: `git commit` there, `cat` in
// `cd app && cat > notes.md <<EOF`, and `bash` in `bash -c "$(cat <<EOF`. Both
// have to be writers, and so does every command nested between them, including
// one whose `$(` was opened in `earlier`, the lines before this one.
//
// The body is read whenever the text could go on to something that runs it, or
// the line hides where it goes: a pipe after the `<<` (`cat <<EOF | bash`),
// process substitution (`tee >(bash) <<EOF`), or a line continued with `\`.
// A backslash or backtick before the `<<` is read the same way, because the
// quote tracking here doesn't model escapes or backtick substitution. So is a
// body that `cat` or `tee` writes when another command follows on the line, as
// in `cat <<EOF > x.sh && bash x.sh`.
function heredocFeedsWriter(line: string, match: RegExpExecArray, earlier: string): boolean {
  const before = line.slice(0, match.index)
  const after = line.slice(match.index + match[0].length)
  if (after.includes("|") || line.includes(">(") || line.includes("<(") || line.trimEnd().endsWith("\\")) {
    return false
  }
  if (before.includes("\\") || before.includes("`")) return false
  const inner = before.split(/[;|&`]|\$\(/).pop()!
  const receiver = lastUnquotedSegment(before)
  // The line is also checked alone, so a quote misread in `earlier` can't hide a
  // command on it.
  const commands = [inner, receiver, ...enclosingCommands(before), ...enclosingCommands(earlier + before)]
  const writesFile = commands.some(part => FILE_WRITERS.includes(firstWords(part.trim().replace(/^\(+/, ""), 1)))
  if (writesFile && NEXT_COMMAND.test(after)) return false
  return commands.every(startsWithWriter)
}

// With an unquoted delimiter (`<<EOF`), the shell runs these inside the body.
const SUBSTITUTION = /`|\$\(/

// Drops the heredoc bodies that are text being written, not commands. Only a
// body fed to one of HEREDOC_WRITERS is dropped, and only if the shell runs
// nothing inside it. Any other body is kept and judged line by line like the
// rest of the command, because it may run and print a file.
function stripHeredocBodies(command: string): string {
  const lines = command.split("\n")
  const kept: string[] = []
  const commands: string[] = []
  let index = 0
  while (index < lines.length) {
    const line = lines[index]
    kept.push(line)
    const earlier = commands.map(previous => previous + "\n").join("")
    commands.push(line)
    index++
    const match = HEREDOC_START.exec(line)
    if (!match || !heredocFeedsWriter(line, match, earlier)) continue
    const [, quote, delimiter] = match
    let end = index
    while (end < lines.length && lines[end].trim() !== delimiter) {
      end++
    }
    const body = lines.slice(index, end)
    // Marked as text and kept in one segment, so wording such as "test" or "cp"
    // isn't taken for a command in SAFE_VERBS.
    if (!quote && SUBSTITUTION.test(body.join("\n"))) {
      kept.push(...body.map(line => "heredoc text: " + line.replace(/[;|&]/g, " ")))
    }
    index = end + 1
  }
  return kept.join("\n")
}

export function disclosesSecret(command: string): boolean {
  const stripped = stripHeredocBodies(command)
  for (const segment of stripped.split(/[;|&\n]/)) {
    let scannable = segment.replace(EXAMPLE_FILE, "")
    scannable = scannable.replace(REDIRECT_TARGET, "")
    if (!SECRET_PATH.test(scannable)) continue
    const verb = firstWords(segment)
    if (SAFE_VERBS.some(safe => verb === safe || verb.startsWith(safe + " "))) continue
    return true
  }
  return false
}

// Sample paths for testing a grep tool's `include` glob. A plain grep skips
// these because they are gitignored, but ripgrep lets a glob override
// .gitignore, so `include: "*"` or `".e*"` searches them and returns their
// lines (opencode 1.18.32, 2026-10-04). The `.env` list covers the variants
// dotenv loads per environment; an `include` that spells a secret name outright
// is caught by SECRET_PATH whether or not it is listed here.
const SECRET_SAMPLES = [
  ".env", ".env.local",
  ".env.development", ".env.development.local",
  ".env.test", ".env.test.local",
  ".env.production", ".env.production.local",
  ".env.staging",
  ".kamal/secrets", ".kamal/secrets.staging",
  "config/master.key", "config/credentials/production.key",
]

const GREP_MESSAGE = `Blocked: that search would read a file holding live secret values.

Either \`path\` names one, or \`include\` is a glob that matches one. A glob
overrides .gitignore, so even "*" searches .env and returns its lines. Narrow
\`include\` to the file types you mean (e.g. "*.rb"), or leave it unset.
To learn what a secrets file holds, use bin/secrets names / check.`

export function grepReadsSecret(args: { path?: unknown, include?: unknown }): boolean {
  if (typeof args.path === "string" && SECRET_PATH.test(args.path.replace(EXAMPLE_FILE, ""))) {
    return true
  }
  if (typeof args.include === "string" && args.include !== "") {
    if (SECRET_PATH.test(args.include.replace(EXAMPLE_FILE, ""))) return true
    const glob = new Bun.Glob(args.include)
    // ripgrep matches a glob with no slash against the basename, so try both.
    return SECRET_SAMPLES.some(path => glob.match(path) || glob.match(path.split("/").pop()!))
  }
  return false
}

// The two editors disagree on the hook API and on one tool's name:
//
//   V1  default export `{ server() }`          tool named `bash`
//   V2  default export `{ id, setup() }`       tool renamed `shell`
//
// `grep` is `grep` in both. The decision is shared; only the plumbing differs.
type ToolArgs = { command?: unknown, path?: unknown, include?: unknown }

const SHELL_TOOLS = ["shell", "bash"]

const UNREADABLE_MESSAGE = `Blocked: the secret guard could not read this tool call's arguments.

The plugin (.opencode/plugins/deny-secret-reads.ts) expects a shell call's
command as a string, and a grep call's arguments as an object. If opencode has
changed what it passes to plugins, update the plugin and its tests rather than
removing it.`

// A shell or grep call whose arguments can't be read is refused rather than
// allowed: if opencode ever changes the shape it passes, a guard that quietly
// allows everything protects nothing, while one that refuses everything gets
// noticed the same day. (The shape matched @opencode/plugin 2.4.0's
// `execute.before` on 2026-11-23.)
export function blockedMessage(tool: string, args: unknown): string | undefined {
  const fields = typeof args === "object" && args !== null ? args as ToolArgs : undefined
  if (SHELL_TOOLS.includes(tool)) {
    const command = fields?.command
    if (typeof command !== "string") return UNREADABLE_MESSAGE
    if (disclosesSecret(command)) return MESSAGE
  }
  if (tool === "grep") {
    if (fields === undefined) return UNREADABLE_MESSAGE
    if (grepReadsSecret(fields)) return GREP_MESSAGE
  }
  return undefined
}

const denySecretReads: Plugin.Plugin & PluginModuleV1 = {
  id: "deny-secret-reads",
  // V2: hooks are registered on the tool domain. The hook also runs for a call
  // the model makes through Code Mode's `execute`.
  async setup(ctx) {
    await ctx.tool.hook("execute.before", (event) => {
      const message = blockedMessage(event.tool, event.input)
      if (message !== undefined) throw new Error(message)
    })
  },
  // V1: the old hook map. V2 ignores `server`; V1 ignores `id` and `setup`.
  async server() {
    return {
      "tool.execute.before": async (input, output) => {
        const message = blockedMessage(input.tool, output.args)
        if (message !== undefined) throw new Error(message)
      },
    }
  },
}

export default denySecretReads
