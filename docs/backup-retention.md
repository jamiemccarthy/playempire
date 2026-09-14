# Backup retention and cost

Checked 2026-09-13. The Hetzner console is authoritative for snapshot
pricing and the VM's disk size — re-check both before acting on any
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

Empire has two game types: a blitz updates every 10 minutes and lasts
about 24 hours; a long-term game updates daily or every few days and
lasts 2-6 months. The `EMPIRE_BACKUP_KEEP` count of 288 is therefore
~2 days for a blitz but ~288 days for a daily-update game. The hook
prunes to this count on every run (`ls -t | tail -n +289 | xargs rm`).

## VM disk

The VM is a Hetzner CX23 (Nuremberg). The disk size and used space
should be checked on the console or via `df -h` on the host. As of
2026-09-13, the dev container reports a 98 GB disk with 41 GB used,
but that is the dev host, not the production VM.

## Hetzner snapshots

Hetzner offers two VM-level backup features:

- **Snapshots**: manual or automated, charged per GB of disk per
  month. Created from the Hetzner console or API. A snapshot captures
  the entire VM disk at a point in time.
- **Backups**: automated daily, charged as 20% of the server price
  per month. Cannot be triggered manually.

Either would provide an off-disk copy of the game volumes, since the
Docker volumes live on the VM's filesystem. Check the Hetzner console
for current pricing and enable one if the on-VM archives are the only
backup.

## What is not backed up

- The Neon database (Postgres) has its own backup mechanism through
  Neon's point-in-time recovery. This is separate from the Empire
  game data archives.
- R2 (Active Storage) is durable storage on Cloudflare's side.
- The game data archives are uploaded to R2 by `BackupUploadJob`,
  which runs every 10 minutes and uploads each game's newest archive
  if it is not already in R2. Uploads therefore happen once per
  update — every 10 minutes for a blitz, daily or every few days for
  a long-term game. Stored under `backups/<container_name>/`, pruned
  to the same 288-object count as the local copies. R2 provides
  off-VM durability; the local `/backup` volume is the immediate copy.
