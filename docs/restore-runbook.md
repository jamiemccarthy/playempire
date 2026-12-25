# Restoring a game from backup

Before every update, Empire runs `empire-backup` (its `pre_update_hook`), which
writes a tar.gz archive of the game's data directory to the game's backup
volume. `BackupUploadJob` copies the newest one to R2, in the private bucket
`playempire-production-backups`, under `backups/<game_id>/`. An archive is the only thing that can restore a game.
This runbook covers checking that an archive restores, in a throwaway
container; restoring one in place when a game's data is damaged; and
rebuilding a game when its container and volumes are gone, on a new VM or the
same one.

## What you need

- SSH access to the VM, as `root`. Its address is in `.kamal/host`, which git
  ignores; on a new laptop, copy it from the Hetzner console.
- The game's id. Its container is `playempire-game-<id>` and its volumes are
  `playempire-game-<id>-config`, `-data` and `-backup` (`GameContainers`).
- The image the game was created from, which may be older than the one new
  games use. Its container knows it, as below. If the container is gone, the
  game's row has it: `Game.find(<id>).server_image` in `kamal console` (D-88).
- The tools image, `GameContainers::Docker::PRODUCTION_TOOLS_IMAGE` in
  `game_containers/lib/game_containers/docker.rb`. The pre-app-boot hook keeps
  it on the host.

The game image has no shell, so every step that lists, copies or unpacks files
runs in the tools image. It runs as the same unprivileged user (uid 10001) as
the server, so the files it unpacks belong to the server. Don't use another
image, such as `alpine`, for this: it runs as root, and the server can't write
the files root unpacks.

The commands below set these first, with the game's id and the tools image
from the file:

```bash
ssh root@"$(cat .kamal/host)"
GAME=playempire-game-7
IMAGE=$(docker inspect --format '{{.Config.Image}}' $GAME)
TOOLS=ghcr.io/jamiemccarthy/empserver:tools-sha-...
```

## Before you start

Pick a time well clear of the game's next update, which the game's page shows.
The hook holds the update lock while it writes, and stopping a server does not
wait for an update in progress, so stopping one mid-update can damage the data.

## Find the archive

```bash
docker run --rm --network none -v $GAME-backup:/volume:ro $TOOLS \
  sh -c 'ls -t /volume/*.tar.gz | head -5'
# /volume/20261018T142300Z.tar.gz
# ...
ARCHIVE=20261018T142300Z.tar.gz
```

If the backup volume is gone, fetch the archive from R2, as in step 2 of
"Rebuilding a game whose container and volumes are gone".

## Checking an archive restores (throwaway container)

This unpacks the archive into a fresh volume and starts a server on it, with
the game's own config and no network. The game itself is untouched.

```bash
docker volume create restore-test-data
docker run --rm --network none \
  -v restore-test-data:/volume -v $GAME-backup:/backup:ro $TOOLS \
  tar xzf /backup/$ARCHIVE -C /volume

docker run -d --name restore-test --network none \
  --cap-drop ALL --security-opt no-new-privileges --read-only \
  -v $GAME-config:/usr/local/etc/empire:ro \
  -v restore-test-data:/usr/local/var/empire \
  $IMAGE
```

Check that it stays up and that its log shows it starting without errors:

```bash
docker ps --filter name=restore-test
docker run --rm --network none -v restore-test-data:/volume:ro $TOOLS \
  tail -20 /volume/server.log
```

Then clean up:

```bash
docker rm -f restore-test
docker volume rm restore-test-data
```

## Restoring in place (real recovery)

### 1. Stop the game

Stop it from the game's admin page, so its status stays in step, or with
`docker stop $GAME`.

### 2. Keep a copy of the damaged data on the host

Keep it on the host, not in the backup volume. Anything named `*.tar.gz`
there would be counted, uploaded and pruned as an archive.

```bash
docker run --rm --network none -v $GAME-data:/volume:ro $TOOLS \
  tar czf - -C /volume . > /root/$GAME-damaged-$(date -u +%Y%m%dT%H%M%SZ).tar.gz
```

### 3. Replace the data

```bash
docker run --rm --network none \
  -v $GAME-data:/volume -v $GAME-backup:/backup:ro $TOOLS \
  sh -c 'find /volume -mindepth 1 -delete && tar xzf /backup/'"$ARCHIVE"' -C /volume'
```

### 4. Start the game and check it

Start it from the admin page, or with `docker start $GAME`. Open the game's
play page and check that the world is as it was at the archive's time.
`GameStatusRefreshJob` updates the game's `turn` and `next_update_at` columns
within an hour, or within a minute of the next update if that is sooner.

When the game is playing normally again, delete the copy from step 2. It
holds every country's password.

## Rebuilding a game whose container and volumes are gone

Everything needed is off the VM: the archives in R2, and in Postgres the
game's row, its image (`server_image`, D-88) and its config files
(`GameConfig`, D-89).

Rehearsed in development on 2026-12-22, on a game created from an older image
than the current one: steps 3 to 5 as written, and step 1 by writing the same
files without the database. Not yet done in production.

### If the VM itself is gone

Get the app running on a new VM first. Nothing here has been rehearsed.

1. Create a VM like the old one (CLAUDE.md § Production topology), with the
   public half of the deploy key (`SSH_PRIVATE_KEY` in GitHub's `production`
   environment) allowed to log in as root, and the same Hetzner firewall.
2. In `config/deploy.yml`, change the IP address for every role. It is also in
   this file and CLAUDE.md.
3. Run `bundle exec kamal server bootstrap` from the laptop, which installs
   Docker. Then run `getent group docker` on the host, and put that number in
   the `game-containers` role's `group-add`.
4. Point the Cloudflare DNS records at the new address, and push to deploy.
   The pre-app-boot hook creates the games network and pulls the current
   images.
5. Run `dotenv bin/check-origin-firewall`.

Until each game is rebuilt, the reconciler reports it as a missing container.

### 1. Write the config files back

In `kamal console`:

```ruby
game = Game.find(7)
GameConfig.restore(game)   # => ["econfig", "ship_types", "schedule"]
game.server_image          # => "ghcr.io/jamiemccarthy/empserver:sha-..."
```

A game from before 2026-12-20 has no `ship_types`, and doesn't need one.

### 2. Fetch the newest archive

In the same console:

```ruby
R2BackupUploader.new(game).download_newest("/rails/tmp")
# => "/rails/tmp/20261018T142300Z.tar.gz"
```

On the host, set the names, then copy the archive into the backup volume and
delete the web container's copy. Piping it through the tools image, rather
than using `docker cp`, makes it belong to the server.

```bash
GAME_ID=7
GAME=playempire-game-$GAME_ID
IMAGE=ghcr.io/jamiemccarthy/empserver:sha-...        # game.server_image
TOOLS=ghcr.io/jamiemccarthy/empserver:tools-sha-...
ARCHIVE=20261018T142300Z.tar.gz
WEB=$(docker ps -q --filter label=service=playempire --filter label=role=web)

docker exec $WEB cat /rails/tmp/$ARCHIVE | \
  docker run --rm -i --network none -v $GAME-backup:/volume $TOOLS \
  sh -c "cat > /volume/$ARCHIVE"
docker exec $WEB rm /rails/tmp/$ARCHIVE
```

### 3. Unpack it into a new data volume

Do this before anything starts the game. `docker volume ls` should not list
`$GAME-data` yet; if it does, use "Restoring in place" instead.

```bash
docker run --rm --network none \
  -v $GAME-data:/volume -v $GAME-backup:/backup:ro $TOOLS \
  tar xzf /backup/$ARCHIVE -C /volume
```

### 4. Create the container on the game's own image

The app creates containers only from the current image, so run its code
directly, in the one container that can reach Docker. That gives the game the
same limits, network and lockdown as any other.

```bash
SERVICE=$(docker ps -q --filter label=service=playempire --filter label=role=game-containers)
docker pull $IMAGE
docker exec $SERVICE ruby -rbundler/setup -r./game_containers/lib/game_containers -e '
  puts GameContainers::Docker.new(image: ARGV[1]).create(
    game_id: Integer(ARGV[0]), env: { "EMPIRE_BACKUP_KEEP" => "288" })' $GAME_ID $IMAGE
```

288 is `GameOptions::BACKUP_KEEP`, the only variable the image reads. The
world's settings are in the econfig.

### 5. Start the game and check it

Start it from the admin page, and check it as in "Restoring in place", step 4.
Then run `bin/check-game-containers`.

## What a restore loses

An archive is made just before an update, so the newest one holds the world as
it was before the last update that ran. Everything players did after it is
gone, and the game's turn number goes back. Tell the players. Snapshots
already taken of the turns that are played again are kept, not replaced, so
the game's history shows those turns as they first happened.

## Notes

- Archives hold every country's Empire password and the deity password, all
  generated by the app. Treat an archive, and the copy from step 2, as a
  secret.
- The server's log, `server.log`, isn't in the archive. A restored game starts
  a new one.
