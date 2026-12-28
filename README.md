# Playempire

A port, to a modern Rails website, of the 50-year-old real-time multiplayer
computer strategy game *Empire*.

Cities build armies and fleets, the map stays dark until someone sails into it,
and the world keeps moving whether or not you are watching.

The site is live at [playempire.net](https://playempire.net/).

## Getting started

Requires Ruby 4.0.10 (via rbenv), Docker, and libvips.

```bash
bin/setup                  # bundle, fetch what comes from Empire's source, prepare the database, seed
cp .env.example .env       # then fill in the values (see below)
bin/dev                    # Puma on localhost:3000, Sass, jobs, game-containers service
```

The development database runs in Docker on **host port 5436**, not the default
5432:

```bash
docker run -d --name playempire-postgres-dev \
  -e POSTGRES_PASSWORD=postgres -p 127.0.0.1:5436:5432 \
  -v playempire-pgdata:/var/lib/postgresql pgvector/pgvector:pg18
```

`.env` is gitignored and holds development credentials only — the R2
development bucket keys and the Sentry DSN. Production values are GitHub
Actions environment secrets, never files in the repo. `.env.example` lists
every name.

### Running a game locally

A game needs two Empire images, built from the sibling
[`empserver-docker`](https://github.com/jamiemccarthy/empserver-docker)
checkout. `bin/dev` starts the gateway alongside the app, listening on
127.0.0.1 only.

```bash
(cd ../empserver-docker && \
  docker build -f docker/Dockerfile --target server -t empserver:4.4.1 . && \
  docker build -f docker/Dockerfile --target tools -t empserver:tools .)
```

Then create a game from `/admin`. Each game container publishes its Empire
port on 127.0.0.1 (`GameContainers::DEV_PORT_BASE` plus the game's id).

### Common commands

```bash
bundle exec rake rspec:claude      # run the specs (logs output, captures the seed)
bin/rubocop -a                     # lint, with autocorrect
bin/brakeman                       # security scan
```

## Stack

Ruby 4.0.10 and Rails 8.1.4, PostgreSQL 18 with pgvector, server-rendered views
with Hotwire, SCSS through dartsass-rails, and RSpec with FactoryBot. Solid
Queue, Solid Cache, and Solid Cable all run on the primary Postgres database
rather than Redis, and jobs run inside the Puma process rather than a separate
container.

Deploys go out through Kamal 2 to a single Hetzner VM in Nuremberg, with the
database on Neon in Frankfurt — about 300km apart, so the app-to-database hop
stays around 5-8ms. Cloudflare sits in front as DNS and proxy, and also
provides R2 for file storage. Errors go to Sentry, logs to Better Stack by way
of Vector, and mail through Brevo's SMTP relay.

`CLAUDE.md` is the detailed reference for all of the above, including the parts
that are deliberately unfinished.

## Deploying

`git push origin main` runs CI and, if every job is green, deploys through
Kamal. There is no manual deploy step. The `deploy-and-verify` skill covers the
post-deploy checks.

## Architecture decisions

Recorded in full in [`docs/PROJECT_ADR.md`](docs/PROJECT_ADR.md). The short
version:

**Postgres for everything.** Solid Queue, Solid Cache, and Solid Cable mean one
datastore to run, back up, and pay for. Real-time play is the place this will
strain first: Solid Cable stores each broadcast as a database row and finds it
by polling, so when broadcast latency or write volume becomes the limit, Action
Cable moves to Redis or AnyCable. That is a known future step, not a surprise.

**SCSS rather than Tailwind.** Works with the cascade instead of replacing it,
keeps utility classes out of the markup, and compiles through Dart Sass with no
Node.js in the build. See [`docs/STYLEGUIDE.md`](docs/STYLEGUIDE.md) before
writing any CSS.

**Cloudflare R2 rather than S3.** No egress fees, an S3-compatible API, and it
sits on the same edge already serving the site.

**Kamal rather than a platform-as-a-service.** Substantially cheaper, no vendor
lock-in, zero-downtime deploys, and full control of the host.

**Hosted in Europe.** Hetzner's inexpensive CX and CAX server lines are EU-only,
and the nearest US equivalent costs about three times as much for half the
memory. The cost is roughly 90-110ms per click for a US player, which a world
advancing every few seconds absorbs.

## Running costs

As of 2026-09-14; each provider's console is authoritative.

| Service | Cost | Notes |
|---|---|---|
| Hetzner CX23 | €6.49/mo (net) | 2 vCPU, 4 GB, 20 TB transfer |
| Neon | paid tier | The pollers keep the compute awake, so it never idles down |
| Cloudflare | $0 | DNS, proxy, and R2 within the free tier |
| Sentry | $0 | Free tier |
| Better Stack | $0 | 1 GB of logs per month |
| Brevo | $0 | 300 emails/day, a hard cap |

## Claude Code skills

The repo carries its own skills under `.claude/skills/`, loaded on demand.
`CLAUDE.md`'s "Gotchas — where to look" table says which one to load for what.

## License

Copyright © 2026 James R. McCarthy. All rights reserved.

The source code is published so that people can read it. No license is granted
to use, copy, modify or distribute it, except as GitHub's Terms of Service
allow. Material from *Empire* remains under Empire's own license.

*Empire* itself is a separate program under the GNU General Public License,
version 3 or later. Its source, with the changes made for this site, is in
[`empserver-docker`](https://github.com/jamiemccarthy/empserver-docker).
`bin/setup` fetches the manual pages and other files the site takes from
Empire, and they are not part of this repository. Decision D-2 in
[`docs/RATIONALE.md`](docs/RATIONALE.md) has the details, and the site's
[credits page](https://playempire.net/credits) names Empire's authors.
