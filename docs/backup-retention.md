# Backup retention and cost

Checked 2026-09-14 via the Hetzner Cloud API (`GET /v1/pricing`).
The Hetzner console is authoritative — re-check before acting on any
figure here.

## Archive sizes (measured 2026-09-13)

Measured on a development game with a small world and no player activity:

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
| pre_update_hook archives | `GameOptions::BACKUP_KEEP` (288) | blitz: ~2 days; long-term: ~288 days | `/backup` volume (on-VM) |
| R2 archive uploads | the same count per game | same | Cloudflare R2, private bucket `playempire-production-backups` (`backups/<game_id>/`) |

Empire has two game types: a blitz updates every 10 minutes and lasts
about 24 hours; a long-term game updates daily or every few days and
lasts 2-6 months. A count of 288 is therefore ~2 days for a blitz but
~288 days for a daily-update game. The game container receives it as
`EMPIRE_BACKUP_KEEP`, and `empire-backup` deletes the oldest archives
beyond it on every run; `R2BackupUploader` prunes R2 to the same count.

`BackupUploadJob` runs every 10 minutes and uploads each game's newest
archive to R2 if it is not already there. Uploads therefore happen
once per update — every 10 minutes for a blitz, daily or every few
days for a long-term game. R2 provides off-VM durability; the local
`/backup` volume is the immediate copy.

A finished game keeps its archives. Destroying a game deletes them, from the
VM with its volumes and from R2 (`GameBackupRemovalJob`).

## VM disk

The VM is a Hetzner CX23 at nbg1 (Nuremberg): 2 vCPU, 4 GB RAM,
40 GB NVMe disk, €6.49/month (net). Check `df -h` on the host for
current used space.

## What is not backed up

- A game's config files (econfig, ship types, schedule) aren't in the
  archives. Postgres keeps a copy (`GameConfig`), so Neon's recovery covers
  them.
- The Neon database (Postgres) has its own backup mechanism through
  Neon's point-in-time recovery. This is separate from the Empire
  game data archives.
- R2 (Active Storage) is durable storage on Cloudflare's side.
