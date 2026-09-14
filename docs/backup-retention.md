# Backup retention and cost

Checked 2026-09-14 via the Hetzner Cloud API (`GET /v1/pricing`).
The Hetzner console is authoritative — re-check before acting on any
figure here.

## Archive sizes (dev game, measured 2026-09-13)

The dev game (alpha, id=3) has a small world with no player activity:

- Data directory: 1.5 MB
- One tar.gz archive: ~117 KB
- 288 archives (the hook's retention count): ~33 MB

A real game with players will be larger — more sectors explored, more
units, more nation records — but Empire's data files are fixed-size
binary tables, not append-only logs. The nation table grows with the
number of countries; the map grows with explored sectors. Even a
full 64x32 world with 20 active countries is unlikely to exceed a
few MB per archive.

## Retention

| What | How many | How long | Where |
|---|---|---|---|
| pre_update_hook archives | 288 (EMPIRE_BACKUP_KEEP) | blitz: ~2 days; long-term: ~288 days | `/backup` volume (on-VM) |
| R2 archive uploads | 288 per game | same | Cloudflare R2 (`backups/<game_id>/`) |

Empire has two game types: a blitz updates every 10 minutes and lasts
about 24 hours; a long-term game updates daily or every few days and
lasts 2-6 months. The `EMPIRE_BACKUP_KEEP` count of 288 is therefore
~2 days for a blitz but ~288 days for a daily-update game. The hook
prunes to this count on every run (`ls -t | tail -n +289 | xargs rm`).

`BackupUploadJob` runs every 10 minutes and uploads each game's newest
archive to R2 if it is not already there. Uploads therefore happen
once per update — every 10 minutes for a blitz, daily or every few
days for a long-term game. R2 provides off-VM durability; the local
`/backup` volume is the immediate copy.

## VM disk

The VM is a Hetzner CX23 at nbg1 (Nuremberg): 2 vCPU, 4 GB RAM,
40 GB NVMe disk, €6.49/month (net). Check `df -h` on the host for
current used space.

## What is not backed up

- The Neon database (Postgres) has its own backup mechanism through
  Neon's point-in-time recovery. This is separate from the Empire
  game data archives.
- R2 (Active Storage) is durable storage on Cloudflare's side.
