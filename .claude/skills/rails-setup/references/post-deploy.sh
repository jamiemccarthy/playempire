#!/usr/bin/env bash
# Runs after every kamal deploy. All steps are idempotent.
#
# There is deliberately no `docker login` step here, and none should be added.
# Kamal supplies a registry credential at deploy time, and a deploy is the only
# moment anything needs to pull — a container restart reuses the local image.
# A long-lived token on the host would be standing privilege with nothing to
# spend it on, and badly over-scoped besides: ghcr.io accepts only classic
# PATs, which grant their scopes across the whole GitHub account rather than
# one repository, so anyone who reached the VM would gain read access to every
# private package the account owns.
#
# The consequence is intended, not a gap to close: between deploys the host
# cannot pull. If an image is ever pruned, recover by deploying rather than by
# putting a credential back on the host.
set -euo pipefail

for HOST in ${KAMAL_HOSTS//,/ }; do

  # ── Unattended security upgrades ────────────────────────────────────────────
  ssh "root@$HOST" "dpkg -l unattended-upgrades | grep -q '^ii'" 2>/dev/null \
    || ssh "root@$HOST" "apt-get install -y unattended-upgrades \
         && dpkg-reconfigure -f noninteractive unattended-upgrades \
         && echo '[post-deploy] unattended-upgrades enabled'"

  # ── Vector: patch vector.yaml ────────────────────────────────────────────────
  # We patch BetterStack's vector.yaml directly rather than using a supplementary
  # config file. Supplementary config files require all mandatory sink fields to
  # be present even for partial overrides — you can't just change `inputs`.
  #
  # Patches applied (both idempotent, and both reasserted on every run so a
  # changed rule reaches hosts that already have the old one spliced in):
  #   1. kamal_proxy_port80_filter: drops noisy kamal-proxy HTTP/80 request logs
  #   2. host_metrics filesystem exclusions: skips the mounts Vector cannot
  #      statvfs — Docker's overlay/netns mounts and the kernel pseudo-
  #      filesystems under /sys. Each one it tries logs a Permission denied
  #      error every scrape interval, and none of them report disk usage.
  #
  # Clean up the old supplementary-config approach if it's still present.
  ssh "root@$HOST" 'bash -s' << 'CLEANUP'
CHANGED=0
[ -f /etc/vector/kamal-filter.yaml ] && rm /etc/vector/kamal-filter.yaml && CHANGED=1
[ -f /etc/systemd/system/vector.service.d/extra-config.conf ] \
  && rm /etc/systemd/system/vector.service.d/extra-config.conf && CHANGED=1
[ "$CHANGED" = "1" ] && systemctl daemon-reload || true
CLEANUP

  # Vector is installed in Phase 4 step 4, which runs *after* the first
  # `kamal setup`. Without this guard the Python below raises FileNotFoundError,
  # `set -e` aborts the hook, and Kamal reports the whole deploy as failed even
  # though it succeeded. Keep this as the last step in the per-host loop, or
  # `continue` will skip whatever gets added after it.
  if ! ssh "root@$HOST" "test -f /etc/vector/vector.yaml"; then
    echo "[$HOST] /etc/vector/vector.yaml absent — Vector not installed yet, skipping log filter"
    continue
  fi

  RESULT=$(ssh "root@$HOST" python3 << 'PYTHON'
import yaml, sys, copy

FILTER_NAME = 'kamal_proxy_port80_filter'

# Drops DEBUG/INFO logs from kamal-proxy (request noise); keeps WARN and above.
# Thruster's own request logs are suppressed at source via THRUSTER_LOG_LEVEL=warn.
#
# Read the container name from `.docker`. BetterStack's docker_parser transform
# runs immediately upstream and does `.docker = del(.)`, moving every field
# under that key, so a bare `.container_name` is null here and the condition
# would keep every event. The top-level fallback keeps this working if
# BetterStack changes its parser.
#
# `.message` can arrive as a string OR as an already-parsed object, so normalize
# both shapes to a JSON string and re-parse, and the level check works either way.
CONDITION_SOURCE = (
    'raw = if is_object(.message) { encode_json(.message) } else { string(.message) ?? "" }\n'
    'parsed = parse_json(raw) ?? {}\n'
    'name = string(.docker.container_name) ?? string(.container_name) ?? ""\n'
    '!(name == "kamal-proxy" && '
    '(parsed.level == "INFO" || parsed.level == "DEBUG"))\n'
)

with open('/etc/vector/vector.yaml') as f:
    c = yaml.safe_load(f)
before = copy.deepcopy(c)

transforms = c.setdefault('transforms', {})
sources    = c.get('sources', {})
sinks      = c.get('sinks', {})

# 1. Port-80 filter — splice between the non-metrics sink and its existing inputs.
# We don't care which transforms feed the sink; we just relay the sink's current
# inputs to our filter and then point the sink at the filter. Resilient to
# whatever upstream topology BetterStack ships in vector.yaml.
if FILTER_NAME not in transforms:
    log_sink_name = next((n for n in sinks if 'metrics' not in n), None)
    if not log_sink_name:
        print('ERROR: could not find non-metrics log sink', file=sys.stderr)
        sys.exit(1)

    log_sink = sinks[log_sink_name]
    existing_inputs = log_sink.get('inputs', [])
    if not existing_inputs:
        print(f'ERROR: log sink {log_sink_name} has no inputs', file=sys.stderr)
        sys.exit(1)

    transforms[FILTER_NAME] = {
        'type': 'filter',
        'inputs': existing_inputs,
        'condition': {'type': 'vrl', 'source': CONDITION_SOURCE},
    }
    log_sink['inputs'] = [FILTER_NAME]

# Reassert the condition every run. The splice above happens only once per host,
# so without this a corrected condition would never reach a host that already
# has the transform.
transforms[FILTER_NAME]['condition'] = {'type': 'vrl', 'source': CONDITION_SOURCE}

# 2. Filesystem exclusions — skip mounts Vector cannot statvfs.
# Excluding by type rather than by mount point: these filesystems report no disk
# usage at all, so nothing is lost, and the type list does not depend on where
# the kernel happens to mount them. Only tracefs was observed erroring, but all
# of these are mounted on a stock Ubuntu box.
for source in sources.values():
    if source.get('type') == 'host_metrics':
        fs = source.setdefault('filesystem', {})
        fs['filesystems'] = {'excludes': [
            'overlay', 'overlayfs', 'nsfs',
            'tracefs', 'debugfs', 'securityfs', 'pstore', 'bpf',
            'configfs', 'fusectl',
        ]}
        fs['mountpoints'] = {'excludes': ['/run/docker/*', '/var/lib/docker/**']}

if c == before:
    print('unchanged')
else:
    with open('/etc/vector/vector.yaml', 'w') as f:
        yaml.dump(c, f, default_flow_style=False, allow_unicode=True)
    print('patched')
PYTHON
  )

  if [ "$RESULT" = "patched" ]; then
    echo "[$HOST] vector.yaml patched, restarting Vector..."
    ssh "root@$HOST" "systemctl restart vector"
    ssh "root@$HOST" "systemctl is-active --quiet vector \
      || { journalctl -u vector -n 30 --no-pager >&2; exit 1; }"
    echo "[$HOST] Vector restarted successfully"
  else
    echo "[$HOST] vector.yaml already up to date"
  fi

done
