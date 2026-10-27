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
import { disclosesSecret, grepReadsSecret } from "../plugins/deny-secret-reads"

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
  // A here-string starts no heredoc, so the next line is still a command.
  `wc -w <<< hello\ncat .env`,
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

const failures: string[] = []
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
console.log(`all ${total} cases pass`)
