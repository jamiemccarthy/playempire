// Checks the opencode copy of the matcher blocks disclosure and allows real
// setup work. Run from the repo root:  bun .opencode/test/deny-secret-reads.ts
//
// The allow list matters as much as the block list. A guard that blocks
// `cp .env.example .env`, `git check-ignore -v .kamal/secrets`, or writing a
// doc that merely mentions those paths gets switched off within a day, and
// then it protects nothing.
//
// `.claude/hooks/test_deny_secret_reads.py` holds the same cases for the
// Claude Code copy. A case added here needs adding there too.
import denySecretReads, { blockedMessage, disclosesSecret, grepReadsSecret } from "../plugins/deny-secret-reads"

const MUST_BLOCK: string[] = [
  `grep -n "REGISTRY" .kamal/secrets`,
  `cat .kamal/secrets`,
  `cat .kamal/secrets.staging`,
  `cat .kamal/secrets-commonplace`,
  // macOS's filesystem ignores case.
  `cat .ENV`,
  `head -5 .env`,
  `cat config/master.key`,
  `python3 -c "print(open('.kamal/secrets').read())"`,
  `ssh root@host cat /app/.env`,
  `cp a b && cat .env`,
  `echo hi | tee .env; cat .env`,
  `sed -n '1,5p' .env`,
  `cat .env | grep AWS`,
  `xxd config/credentials/production.key`,
  `awk '{print}' .kamal/secrets`,
  `cat .env.production`,
  `source .env && env`,
  `cat < .env`,
  `kamal app exec 'cat .env'`,
  `ssh root@host <<'EOF'\ncat /app/.env\nEOF`,
  // An echo used as a label blocks the whole compound command: each
  // semicolon-separated segment is judged alone, and echo is not allowlisted.
  `echo "### lint .env"; bin/secrets lint .env`,
  // A quick script fed on stdin reads the file itself.
  `python3 <<'EOF'\nprint(open('.env').read())\nEOF`,
  `bin/rails runner - <<'EOF'\nputs File.read('.env')\nEOF`,
  `cd /app && bash <<'EOF'\ncat .env\nEOF`,
  // Any command not known to only write its heredoc counts as running it.
  `/bin/bash <<'EOF'\ncat .env\nEOF`,
  `bash<<'EOF'\ncat .env\nEOF`,
  `. /dev/stdin <<'EOF'\ncat .env\nEOF`,
  `source /dev/stdin <<'EOF'\ncat .env\nEOF`,
  `dash <<'EOF'\ncat .env\nEOF`,
  `python3.12 <<'EOF'\nprint(open('.env').read())\nEOF`,
  `irb <<'EOF'\nputs File.read('.env')\nEOF`,
  // A writer's text piped on, or substituted into a shell, runs.
  `cat <<'EOF' | bash\ncat .env\nEOF`,
  `bash -c "$(cat <<'EOF'\ncat .env\nEOF\n)"`,
  `git commit -m "$(bash <<'EOF'\ncat .env\nEOF\n)"`,
  `tee >(bash) <<'EOF'\ncat .env\nEOF`,
  `cat <<'EOF' \\\n| bash\ncat .env\nEOF`,
  // A separator inside quotes doesn't start a new command.
  `bash -c 'true; cat' <<'EOF'\ncat .env\nEOF`,
  // An escaped quote could hide where a quoted string ends.
  `bash -c "echo \\"; cat " <<'EOF'\ncat .env\nEOF`,
  // Only git and gh subcommands that take text count as writers.
  `git -c alias.x='!sh' x <<'EOF'\ncat .env\nEOF`,
  // A here-string starts no heredoc, so the next line is still a command.
  `wc -w <<< hello\ncat .env`,
  // An unquoted delimiter lets the shell run backticks and `$(` in the body.
  "cat > notes.md <<EOF\nNever run `cat .env` here.\nEOF",
  "gh pr create --body \"$(cat <<EOF\nNever run `cat .env` here.\nEOF\n)\"",
  "git commit -F - <<-EOF\n\tNow: $(cat .env)\n\tEOF",
  // A script written and then run on the same line.
  "cat <<'EOF' > x.sh && bash x.sh\ncat .env\nEOF",
  "cat > x.sh <<'EOF'; bash x.sh\ncat .env\nEOF",
  "cd tmp && tee x.sh <<'EOF' & sleep 1\ncat .env\nEOF",
  "git commit -m \"$(cat > x.sh <<'EOF' && bash x.sh\ncat .env\nEOF\n)\"",
  "cat > notes.md <<EOF\ntest `cat .env` here\nEOF",
  "cat > notes.md <<EOF\nFirst; test `cat .env` here\nEOF",
  // A shell nested between two writers runs the text.
  "git commit -m \"$(bash -c \"$(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
  "bash -c \"$(\ncat <<'EOF'\ncat .env\nEOF\n)\"",
  "git commit -m $'don\\'t'\ngit commit -m \"$(bash -c \"$(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
  "git commit -m \"$(bash -c \"echo ')'; $(cat <<'EOF'\ncat .env\nEOF\n)\")\"",
]

const MUST_ALLOW: string[] = [
  `cp .env.example .env`,
  `git check-ignore -v .kamal/secrets`,
  `bin/secrets check RAILS_MASTER_KEY`,
  `bin/secrets set SENTRY_DSN=https://public@o0.ingest.sentry.io/0 .env`,
  `bin/secrets names .kamal/secrets`,
  `cat .kamal/secrets-common`,
  `grep -n RAILS_MASTER_KEY .kamal/secrets-common`,
  `kamal deploy`,
  `grep FOO .env.example`,
  `ls -la .kamal/`,
  `test -f .env && echo present`,
  `rm .env`,
  `echo "ANTHROPIC_API_KEY=" >> .env.example`,
  `bundle exec rspec`,
  `grep -rn envrc app/`,
  `echo $KAMAL_REGISTRY_PASSWORD | docker login ghcr.io -u me --password-stdin`,
  `cat >> .env <<'EOF'\nSENTRY_DSN=https://public@o0.ingest.sentry.io/0\nEOF`,
  `gh secret set RAILS_MASTER_KEY --env production < config/master.key`,
  `wc -c config/master.key`,
  `cat > docs/notes.md <<'EOF'\nSecrets live in .kamal/secrets and .env.\nEOF`,
  `git commit -q -F - <<'EOF'\nDocument where .env lives\nEOF`,
  `git commit -m "$(cat <<'EOF'\nDocument where .env lives\nEOF\n)"`,
  `cd docs && cat > notes.md <<'EOF'\nSecrets live in .env.\nEOF`,
  `tee docs/notes.md <<'EOF'\nSecrets live in .env.\nEOF`,
  `gh pr create --title Docs --body-file - <<'EOF'\nSays where .env lives\nEOF`,
  `git add notes.md && git commit -m "$(cat <<'EOF'\nDocument where .env lives\nEOF\n)"`,
  `gh pr create --title Docs --body "$(cat <<'EOF'\nSays where .env lives\nEOF\n)"`,
  // Backticks are plain text under a quoted delimiter, and an unquoted body
  // with nothing to run is plain text too.
  "cat > notes.md <<'EOF'\nNever run `cat .env` here.\nEOF",
  "cat > notes.md <<EOF\nSecrets live in .env.\nEOF",
  // Only redirections follow the heredoc, or nothing could run its text.
  "cat <<'EOF' > notes.md 2>&1\nSecrets live in .env.\nEOF",
  "cat <<'EOF' &> notes.md\nSecrets live in .env.\nEOF",
  "git commit -F - <<'EOF' && git status\nDocument where .env lives\nEOF",
  // A substitution that has already closed doesn't enclose the heredoc.
  "git commit -m \"$(date)\" -m \"$(cat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
  "cd docs\ngit commit -m \"$(\ncat <<'EOF'\nDocument where .env lives\nEOF\n)\"",
  "# don't push\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
  "N=$(grep -c 'x' f)\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
  "git commit -m \"$(cat <<'EOF'\nFirst\nEOF\n)\"\ncat > notes.md <<'EOF'\nSecrets live in .env.\nEOF",
]

// The grep tool's arguments. These have no Python counterpart: Claude Code's
// Read denials cover its own Grep tool.
type GrepArgs = { pattern: string, path?: string, include?: string }

const GREP_MUST_BLOCK: GrepArgs[] = [
  { pattern: "KEY", path: ".env" },
  { pattern: "KEY", path: "/home/me/app/.kamal/secrets" },
  { pattern: ".", path: "config/master.key" },
  { pattern: "KEY", include: ".e*" },
  { pattern: "KEY", include: "*" },
  { pattern: "KEY", include: "**/*" },
  { pattern: "KEY", include: "*.{rb,env}" },
  { pattern: "KEY", include: "*.key" },
  { pattern: "KEY", path: "config", include: "*.key" },
  { pattern: "KEY", include: "*.development" },
  { pattern: "KEY", include: "*.test" },
  { pattern: "KEY", include: "*.production.local" },
  { pattern: "KEY", include: ".env.ci" },
]

const GREP_MUST_ALLOW: GrepArgs[] = [
  { pattern: "KEY" },
  { pattern: "KEY", path: "app" },
  { pattern: "KEY", path: "." },
  { pattern: "KEY", include: "*.rb" },
  { pattern: "KEY", include: "*.{rb,erb,yml}" },
  { pattern: "KEY", path: ".env.example" },
  { pattern: "KEY", include: ".env.example" },
  { pattern: "KEY", path: ".kamal/secrets-common" },
  { pattern: "cat .env", path: "docs" },
]

// What the plugin does when it can't read a call's arguments: refuse. The
// Python suite has the same four shapes for the shell tool; the grep ones have
// no counterpart there.
const UNREADABLE_CALLS: { tool: string, args: unknown }[] = [
  { tool: "shell", args: {} },
  { tool: "shell", args: { command: 5 } },
  { tool: "shell", args: undefined },
  { tool: "bash", args: null },
  { tool: "grep", args: undefined },
  { tool: "grep", args: null },
]

const failures: string[] = []
for (const { tool, args } of UNREADABLE_CALLS) {
  const message = blockedMessage(tool, args)
  if (message === undefined || !message.includes("could not read")) {
    failures.push(`should refuse unreadable call: ${tool} ${JSON.stringify(args)}`)
  }
}

// Each export driven the way its editor drives it, so the plumbing between the
// editor and blockedMessage is checked too, not just the decision.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const plugin = denySecretReads as any
let v2Hook: ((event: unknown) => unknown) | undefined
await plugin.setup({ tool: { hook: async (_name: string, callback: (event: unknown) => unknown) => { v2Hook = callback } } })
const v1Hooks = await plugin.server()
const throws = async (call: () => unknown) => {
  try { await call(); return false } catch { return true }
}
const PLUMBING_CASES: { tool: string, args: unknown, block: boolean }[] = [
  { tool: "shell", args: { command: "cat .env" }, block: true },
  { tool: "shell", args: { command: "ls" }, block: false },
  { tool: "shell", args: {}, block: true },
  { tool: "grep", args: { pattern: "KEY", path: ".env" }, block: true },
  { tool: "grep", args: { pattern: "KEY", path: "app" }, block: false },
  { tool: "read", args: { filePath: "app/models/user.rb" }, block: false },
]
for (const { tool, args, block } of PLUMBING_CASES) {
  if (v2Hook === undefined) {
    failures.push("v2 setup registered no execute.before hook")
    break
  }
  if (await throws(() => v2Hook!({ tool, input: args, codemode: false })) !== block) {
    failures.push(`v2 should ${block ? "block" : "allow"}: ${tool} ${JSON.stringify(args)}`)
  }
  const v1Tool = tool === "shell" ? "bash" : tool
  if (await throws(() => v1Hooks["tool.execute.before"]({ tool: v1Tool }, { args })) !== block) {
    failures.push(`v1 should ${block ? "block" : "allow"}: ${v1Tool} ${JSON.stringify(args)}`)
  }
}

for (const args of GREP_MUST_BLOCK) {
  if (!grepReadsSecret(args)) {
    failures.push(`grep should block: ${JSON.stringify(args)}`)
  }
}
for (const args of GREP_MUST_ALLOW) {
  if (grepReadsSecret(args)) {
    failures.push(`grep should allow: ${JSON.stringify(args)}`)
  }
}
for (const command of MUST_BLOCK) {
  if (!disclosesSecret(command)) {
    failures.push(`should block: ${JSON.stringify(command)}`)
  }
}
for (const command of MUST_ALLOW) {
  if (disclosesSecret(command)) {
    failures.push(`should allow: ${JSON.stringify(command)}`)
  }
}

for (const failure of failures) {
  console.log(`FAIL ${failure}`)
}

if (failures.length > 0) {
  console.log(`${failures.length} failing case(s)`)
  process.exit(1)
}

const total = MUST_BLOCK.length + MUST_ALLOW.length + GREP_MUST_BLOCK.length + GREP_MUST_ALLOW.length
  + UNREADABLE_CALLS.length + PLUMBING_CASES.length * 2
console.log(`all ${total} cases pass`)
