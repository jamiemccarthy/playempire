# CLAUDE.md scratchpad template

The rails-setup skill maintains a scratchpad section in the project's
`CLAUDE.md`. The scratchpad is **the first thing Claude reads on every
session** until launch, and is deleted entirely once the site is live.

The skill creates the section on first invocation and updates it as
work progresses. **Always update the Status line and Decisions log in
the same edit that completes a step** — a half-updated scratchpad is
worse than no scratchpad.

At the end of setup, before deleting the scratchpad, **fold the durable
decisions into a permanent section of CLAUDE.md proper** (typically
near the Stack / Gotchas sections). Future sessions need to know which
Ruby manager, Postgres setup, etc. this project actually uses; the
scratchpad goes, the facts stay.

## The template

```markdown
## /rails-setup scratchpad — DELETE AFTER LAUNCH

> **Claude, read this before doing anything else in this session.**
> This project is being set up via the `rails-setup` skill.
>
> - **Status: <one of: "ready to start" | "Phase N, step M — in progress" | "Phase N complete, waiting for user to start Phase N+1" | "blocked on user: <reason>">**
> - When the user says "let's continue" or similar, resume at the
>   Status step. Don't restart from Phase 1.
> - When the user asks anything setup-adjacent ("why doesn't X
>   work?", "where do env vars come from?", "is feature Y wired
>   up?"), check the Decisions log and Phase progress below first —
>   many things aren't wired up yet, and the answer often is "we
>   haven't reached that phase."

### Detected environment

(Project name forms come from D0.2 at start of Phase 0. `uname -sm`
runs at the start of Phase 1. Other detected values get added as
Phase 1 progresses.)

- Project name (CamelCase): <e.g. CookingTracker — Ruby module name>
- Project name (snake_case): <e.g. cooking_tracker — DB names, paths, Kamal service>
- Project name (kebab-case): <e.g. cooking-tracker — GitHub repo, Docker image>
- Host OS / arch: <e.g. macOS 15.x / arm64>
- Ruby: <version + manager, e.g. 4.0.5 via rbenv — filled in after D1.2>
- Docker: <Docker Desktop x.y / Rancher Desktop / Colima / not installed — filled in after D1.4>

### Decisions (durable — fold into CLAUDE.md proper at end of setup)

These shape behavior beyond setup. Future Claude sessions will need to
know them. List each with the answer; if the user picked something
non-default, briefly note why.

- Project description (D0.3, free-form 1–3 sentences):
  > <user's verbatim answer here>
- Fit caveats (D0.3, if any): <list adjustments, or "none">
- Homepage controller (D0.4): <HomepageController | other PascalCase name>
- API-only project (D0.5)? <no | yes>
- Devcontainers (D0.6)? <no | yes>
- Ruby version manager: <rbenv | rv | chruby | mise | asdf | rvm | other>
- Docker provider: <Docker Desktop | Rancher Desktop | Colima | other>
- Postgres setup: <docker pgvector/pgvector | native | sqlite | external>
- Postgres major version: <18 | 17 | 16 | 15>
- gh CLI installed? <yes | skipped>
- Region pairing (D2.0): <Hetzner location> / Neon <region> / R2 <WEUR | ENAM | ...>
  — note the VM's server line and price at time of purchase, and whether
  the D2.0 snapshot still matched what you found
- Services in use: <full default set | listing any opt-outs>
- Frontend aesthetic (D6.1, full-stack projects only): <clean utilitarian | editorial | warm/handcrafted | dark futurist | other: "..."> | <skipped — revisit before building real UI>

### Decisions (ephemeral — discarded with this scratchpad)

(Mid-setup choices that don't matter post-launch. Empty by default;
fill in only when something needs to be remembered between sessions
during setup.)

### Human-supplied facts

(Gathered during Phase 2 — service signups.)

- App name (Kamal `service:`): MYAPP
- Domain: yourdomain.com
- Hetzner VM IP: 5.161.x.x
- Hetzner location: <per D2.0, e.g. Nuremberg> — server line: <e.g. CX23>
- SSH key name: id_MYAPP_production_deploy (private key in 1Password)
- GitHub username: GITHUB_USERNAME
- ghcr.io image: ghcr.io/GITHUB_USERNAME/MYAPP
- Sentry project slug: MYAPP (org: YOUR_SENTRY_ORG)
- Neon database: MYAPP_production (<region, per D2.0, e.g. aws-eu-central-1>)
- R2 buckets: MYAPP-development-1 / MYAPP-production-1 (<WEUR | ENAM>, permanent per name)
- Launch flag: :fYYYYMM_launched (auto-derived from flag-creation month)

### Phase progress

- [ ] Phase 0: Preflight (foundational decisions, scratchpad init)
- [ ] Phase 1: Local bootstrap
- [ ] Phase 2: Service signups
- [ ] Phase 3: Production configuration
- [ ] Phase 4: DNS + SSL + kamal setup
- [ ] Phase 5: CI/CD via GitHub Actions
- [ ] Phase 6: Verify + handoff

Format checked-off lines with the completion date in parens, e.g.
`[x] Phase 1: Local bootstrap (2026-06-02)`.

### Notes

(Anything mid-setup worth remembering. Deviations from defaults,
gotchas hit, things to come back to.)
```

## Bootstrap variant — what to insert on the very first invocation

Before the first AskUserQuestion call (D0.1 "ready to start?"), the
scratchpad doesn't exist yet. Insert the template above with **Status:
"ready to start"** and empty Decisions / Phase progress. From that
point onward every session reads the scratchpad first.
