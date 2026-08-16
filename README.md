# Rails Base

A batteries-included Rails 8.1 base repository for rapid twelve-factor app development with a "boring technology" philosophy.

## Philosophy

This base repository embraces:
- **Rails defaults** - Leverage Rails 8's modern tooling (Solid Queue, Solid Cache, Propshaft, Hotwire)
- **Boring technology** - Proven, stable tools over cutting-edge experiments
- **Minimal dependencies** - Only add gems when truly necessary
- **Convention over configuration** - Follow Rails conventions for predictability
- **PostgreSQL for everything** - Avoid Redis/Memcached complexity
- **Server-side rendering** - Hotwire over SPA complexity

## What's Included

### Core Stack
- **Ruby 4.0.5** / **Rails 8.1.3**
- **PostgreSQL 18** with **pgvector** extension
- **Sass/SCSS** via dartsass-rails
- **Hotwire** (Turbo + Stimulus) for interactive UIs
- **Propshaft** for asset serving
- **Import maps** for JavaScript (no Node.js required)

### Development Tools
- **RuboCop** with rubocop-rails-omakase (Rails 8 default)
- **Brakeman** for security scanning
- **RSpec** for testing
- **Bullet** for N+1 query detection
- **Pry-Rails** for better console
- **PgHero** for Postgres monitoring

### Application Gems
- **Pagy** - Pagination (offset and keyset)
- **Flipper** - Feature flags
- **Ahoy** - Analytics and visit tracking
- **strong_migrations** - Catch unsafe migrations

### Third-Party Services (Configured)
- **Sentry** - Error tracking
- **Better Stack** - Log aggregation (via rails_semantic_logger)
- **Resend** - Transactional email (3,000/month free)
- **Cloudflare R2** - File storage (zero egress costs)

### AI Stack
- **No client gem by default** - pick one per project: `ruby_llm` for several providers, `anthropic` or `openai` for one
- **Cloudflare AI Gateway** - Caching, rate limiting, observability; holds the provider key so the app doesn't
- **pgvector** - Vector embeddings in Postgres (add the `neighbor` gem for `nearest_neighbors`)

### Deployment
- **Kamal 2** - Zero-downtime deployments
- **Docker** - Containerized production
- **GitHub Actions** - CI/CD pipeline with auto-deploy

## Quick Start

```bash
# Clone this repository
git clone https://github.com/jamiemccarthy/rails-base my-new-project
cd my-new-project

# Open the project in Claude Code; it will detect the forked rails-base
# and offer to drive you through the `rails-setup` skill (full
# bootstrap from local dev to live production over HTTPS, with
# explicit pause-and-ask decision points).
```

## Documentation

- **[CLAUDE.md](CLAUDE.md)** - Context for AI coding assistants
- **[docs/PROJECT_ADR.md](docs/PROJECT_ADR.md)** - Architecture decision record
- **[.env.example](.env.example)** - Development environment variables

### Claude Code Skills

This repo ships with skills under `.claude/skills/` that Claude Code loads on demand:

- **`rails-setup`** — drives the full new-project bootstrap (Hetzner, Cloudflare, Neon, Sentry, BetterStack, Resend, GHA/Kamal). Decision-driven — pauses at foundational choices (API-only, devcontainers, Ruby manager, Docker provider, Postgres setup, service opt-outs) and records answers in a CLAUDE.md scratchpad for resumability.
- **`rails-authentication`** — opinionated 3-stage signup / signin / password-reset on Rails 8.
- **`deploy-and-verify`** — push-to-main deploy plus Sentry/BetterStack post-deploy checks and Kamal admin commands.
- **`ai-features`** — choosing an LLM client, routing it through Cloudflare AI Gateway, pgvector embeddings, RAG patterns.
- **`r2-upload`** — uploading static assets to Cloudflare R2.
- **`ruby-lookups-and-grouping`** — the class of bug that returns a plausible number instead of raising: duplicate hash keys, nil lookups, derived files with no generator.

## VS Code Setup

This repository includes recommended VS Code extensions:
- Ruby LSP (Shopify)
- Claude Code (Anthropic AI agent)
- ERB syntax highlighting
- GitHub Actions support
- Docker support
- SQL tools for Postgres
- And more...

Open in VS Code and install recommended extensions when prompted.

## Cost Breakdown

Monthly costs for a small production app:

| Service | Cost | Purpose |
|---------|------|---------|
| Hetzner Cloud VM | ~$5 | Application server |
| Neon Postgres | $0 (free tier) | Database with pgvector |
| Resend | $0 | 3,000 transactional emails/month |
| Better Stack | $0 (free tier) | Log aggregation (1GB/month) |
| Cloudflare R2 | ~$1.50 | 100GB file storage |
| Sentry | $0 | Free tier error tracking |
| **Total** | **~$5-7/month** | Full production stack |

**Compare to Heroku:** ~$75-150/month for equivalent setup

## Key Features

### Twelve-Factor App Compliance
✅ Codebase - Single Git repository  
✅ Dependencies - Explicit via Gemfile  
✅ Config - Environment variables  
✅ Backing services - Attached via DATABASE_URL, etc.  
✅ Build, release, run - Kamal handles all three  
✅ Processes - Stateless (Solid Queue for async jobs)  
✅ Port binding - Puma binds to PORT  
✅ Concurrency - Horizontal scaling via Kamal  
✅ Disposability - Fast startup/shutdown  
✅ Dev/prod parity - Docker ensures consistency  
✅ Logs - stdout via Better Stack  
✅ Admin processes - `kamal app exec`  

### Developer Experience
- **Fast local development** - `bin/dev` starts everything
- **Auto-deploy** - Push to main → production
- **AI-powered** - Claude Code integration
- **Monitoring** - Errors, logs, Postgres performance

### Security
- Optional Rails 8 authentication — see the `rails-authentication` skill for an opinionated 3-stage signup / signin / password-reset scaffold
- Optional 2FA via TOTP (rotp gem included)
- Brakeman security scanning
- rack-attack rate limiting
- strong_migrations to catch unsafe migrations
- Cloudflare SSL (public) + Thruster origin SSL (Full strict mode)

## Architecture Decisions

### Why Postgres Instead of Redis?
- Rails 8's Solid Queue, Solid Cache, and Solid Cable use Postgres
- Reduces infrastructure complexity (one less service to manage)
- Postgres is more than capable for most caching/queue needs
- pgvector enables AI features without separate vector DB

### Why Sass/SCSS Instead of Tailwind?
- Works with CSS cascade instead of replacing it
- No utility class proliferation in HTML
- Familiar to most Rails developers
- Fast compilation via Dart Sass (no Node.js)
- Aligns with "boring" philosophy

### Why Cloudflare R2 Instead of AWS S3?
- **Zero egress fees** - Critical for user-generated content
- S3-compatible API (easy migration if needed)
- Excellent CDN integration (Cloudflare edge)
- Cheaper storage than S3

### Why Kamal Instead of Heroku?
- 70-80% cost reduction
- Own your infrastructure
- Zero-downtime deployments
- No vendor lock-in
- Full control over configuration

## Upgrade Path

This base repository is designed to scale:
1. **Start simple** - Single Hetzner VM + Neon free tier DB
2. **Add workers** - Scale Kamal to multiple servers as needed
3. **Tune Postgres** - When Solid Queue/Cache needs more throughput
4. **Add CDN** - Cloudflare's free tier handles most needs
5. **Add monitoring** - Upgrade to paid tiers of Sentry/Better Stack/Resend as needed
6. **Consider managed services** - When 24/7 ops becomes costly

## Contributing to Base Repo

This is your personal base repository. Customize it as you learn what works for your projects.

**Suggested workflow:**
1. Start a new project from this base
2. Discover improvements while building
3. Backport valuable changes to this base repo
4. Future projects benefit from lessons learned

## Support

For Rails 8 questions:
- [Rails Guides](https://guides.rubyonrails.org/)
- [Rails Discuss](https://discuss.rubyonrails.org/)

For deployment questions:
- [Kamal Documentation](https://kamal-deploy.org/)
- [Hetzner Cloud Docs](https://docs.hetzner.com/cloud)

---

**Ready to build something?** Fork this repo and open it in Claude Code — the `rails-setup` skill will take it from there.
