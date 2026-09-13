# Restoring a game from backup

Each game container writes a tar.gz archive of its data directory to
`/backup` before every update, via the `pre_update_hook`. This is the
only backup that can restore a game. This runbook covers restoring one
into a throwaway container to verify the backup works, and restoring
one in place if a game's data is corrupted.

## What you need

- SSH access to the VM (`root@192.0.2.1`)
- The game's container name (from `rake game:list` or the admin UI)
- The backup volume name: `<container_name>-backup`

## Before you start

Read `xdump updates` from a deity session to find a time when no
update is running. The `pre_update_hook` holds the update lock while
it writes, and `shutdwn()` does not wait for the update thread, so
stopping a container mid-update can corrupt the data.

```bash
# From a Rails console on the production VM:
kamal console
# > EmpireGateway.run_command(game: "alpha", session_id: <deity session id>, line: "xdump updates")
```

If an update is in progress, wait for it to finish.

## Restoring into a throwaway container (verification)

This creates a fresh container from the same image, copies the archive
into it, and starts the server. The original game is untouched.

### 1. Stop the game container (if verifying in place)

If you are verifying that a backup can be restored (not doing a real
restore), skip this step — run the throwaway container on a different
port.

### 2. Create a throwaway container

```bash
ssh root@192.0.2.1

# Find the newest archive
docker run --rm -v playempire-game-3-backup:/backup alpine \
  sh -c 'ls -t /backup/*.tar.gz | head -1'
# Output: /backup/20260913T142300Z.tar.gz

# Create a throwaway container with a fresh data volume
docker create --name restore-test \
  -v playempire-restore-data:/usr/local/var/empire \
  ghcr.io/jamiemccarthy/empserver:sha-a3e71ab3ccc96f5556f9b86e98887d1200671481

# Copy the archive into the data volume
docker run --rm \
  -v playempire-restore-data:/data \
  -v playempire-game-3-backup:/backup \
  alpine \
  sh -c 'cd /data && tar xzf /backup/20260913T142300Z.tar.gz'

# Start the throwaway container on a different port
docker start -e EMPIRE_PORT=6670 restore-test
```

### 3. Verify the restore

```bash
# Check the server started
docker logs restore-test | tail -20
# Look for "Listening on 0.0.0.0"

# Connect and check the turn number
tools/empire-probe.py POGO peter 'version' 'xdump game'
```

### 4. Clean up

```bash
docker stop restore-test
docker rm -v restore-test
docker volume rm playempire-restore-data
```

## Restoring in place (real recovery)

If a game's data is corrupted and needs to be restored from archive:

### 1. Stop the game container

```bash
ssh root@192.0.2.1
docker stop playempire-game-3
```

### 2. Replace the data volume contents

```bash
# Back up the corrupted data first, in case
docker run --rm \
  -v playempire-game-3-data:/data:ro \
  -v playempire-game-3-backup:/backup \
  alpine \
  sh -c 'cd /data && tar czf /backup/corrupt-$(date -u +%Y%m%dT%H%M%SZ).tar.gz .'

# Clear the data volume and extract the archive
docker run --rm \
  -v playempire-game-3-data:/data \
  -v playempire-game-3-backup:/backup \
  alpine \
  sh -c 'rm -rf /data/* && cd /data && tar xzf /backup/20260913T142300Z.tar.gz'
```

### 3. Restart the game container

```bash
docker start playempire-game-3
docker logs -f playempire-game-3
# Look for "Listening on 0.0.0.0"
```

### 4. Verify

Connect as a deity and check the turn number matches the archive's
timestamp. If the archive was from turn 41, the game should report
turn 41.

## Notes

- Archives contain every country's password in clear text. Treat
  `/backup` as secret — do not copy it anywhere the game data itself
  would not be allowed to go.
- The `alpine` image used in these commands may not be on the VM. Use
  any image that has `sh` and `tar`, or pull alpine first:
  `docker pull alpine`. (The socket proxy denies IMAGE pulls from the
  web container, but these commands run on the host directly via SSH.)
- After a restore, the game's `turn` and `next_update_at` columns in
  Postgres may be stale. `GameStatusRefreshJob` runs every minute and
  will update them on its next pass.
