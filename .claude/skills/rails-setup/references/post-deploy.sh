#!/usr/bin/env bash
# Runs after every kamal deploy. All steps are idempotent.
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
  # Patches applied (both idempotent):
  #   1. kamal_proxy_port80_filter: drops noisy kamal-proxy HTTP/80 request logs
  #   2. host_metrics filesystem exclusions: suppresses Permission denied errors
  #      from Docker overlay/netns mounts that Vector can't statvfs
  #
  # Clean up the old supplementary-config approach if it's still present.
  ssh "root@$HOST" 'bash -s' << 'CLEANUP'
CHANGED=0
[ -f /etc/vector/kamal-filter.yaml ] && rm /etc/vector/kamal-filter.yaml && CHANGED=1
[ -f /etc/systemd/system/vector.service.d/extra-config.conf ] \
  && rm /etc/systemd/system/vector.service.d/extra-config.conf && CHANGED=1
[ "$CHANGED" = "1" ] && systemctl daemon-reload || true
CLEANUP

  RESULT=$(ssh "root@$HOST" python3 << 'PYTHON'
import yaml, sys, copy

FILTER_NAME = 'kamal_proxy_port80_filter'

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
        'condition': {
            'type': 'vrl',
            # Drops DEBUG/INFO logs from kamal-proxy (request noise); keeps WARN+.
            # Thruster request logs are suppressed at source via THRUSTER_LOG_LEVEL=warn.
            #
            # `.message` can arrive as a string OR as an already-parsed object
            # (BetterStack's docker_parser may parse JSON upstream). Normalize
            # both shapes to a JSON string, then re-parse, so the level check
            # works either way.
            'source': (
                'raw = if is_object(.message) { encode_json(.message) } else { string(.message) ?? "" }\n'
                'parsed = parse_json(raw) ?? {}\n'
                '!(.container_name == "kamal-proxy" && '
                '(parsed.level == "INFO" || parsed.level == "DEBUG"))\n'
            ),
        },
    }
    log_sink['inputs'] = [FILTER_NAME]

# 2. Filesystem exclusions — suppress Permission denied from Docker mounts
for source in sources.values():
    if source.get('type') == 'host_metrics':
        fs = source.setdefault('filesystem', {})
        fs['filesystems'] = {'excludes': ['overlay', 'overlayfs', 'nsfs']}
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
