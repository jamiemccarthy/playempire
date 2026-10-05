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
import type { Plugin } from "@opencode-ai/plugin"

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

// Verbs that run a heredoc body as commands, so its body still has to be read.
// Any word on the heredoc's line counts, so `cd app && bash <<EOF` and
// `cat <<EOF | bash` are caught too.
const EXECUTING_VERBS = [
  "ssh", "sh", "bash", "zsh", "eval", "xargs", "docker", "podman",
  "kamal", "kubectl",
  "python", "python3", "ruby", "node", "perl", "bin/rails",
]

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

function stripHeredocBodies(command: string): string {
  const lines = command.split("\n")
  const kept: string[] = []
  let index = 0
  while (index < lines.length) {
    const line = lines[index]
    kept.push(line)
    index++
    const match = HEREDOC_START.exec(line)
    if (!match) continue
    if (splitWords(line).some(token => EXECUTING_VERBS.includes(token.replace(/^\(+/, "")))) continue
    const delimiter = match[2]
    while (index < lines.length && lines[index].trim() !== delimiter) {
      index++
    }
    index++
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
// lines (opencode 1.18.32, 2026-10-04).
const SECRET_SAMPLES = [
  ".env", ".env.local", ".env.production",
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
    const glob = new Bun.Glob(args.include)
    // ripgrep matches a glob with no slash against the basename, so try both.
    return SECRET_SAMPLES.some(path => glob.match(path) || glob.match(path.split("/").pop()!))
  }
  return false
}

const denySecretReads: Plugin = async () => {
  return {
    "tool.execute.before": async (input, output) => {
      if (input.tool === "bash" && typeof output.args.command === "string") {
        if (disclosesSecret(output.args.command)) {
          throw new Error(MESSAGE)
        }
      }
      if (input.tool === "grep" && grepReadsSecret(output.args)) {
        throw new Error(GREP_MESSAGE)
      }
    },
  }
}

export default denySecretReads
