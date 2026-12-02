#!/usr/bin/env bash

describe_simulator() {
  local udid="$1"

  xcrun simctl list devices "$udid" -j | /usr/bin/python3 -c '
import json
import sys

devices = json.load(sys.stdin).get("devices", {})
for runtime, runtime_devices in devices.items():
    for device in runtime_devices:
        if device.get("udid") == sys.argv[1]:
            state = device.get("state", "Unknown")
            already_booted = "true" if state == "Booted" else "false"
            print("\t".join([device["udid"], device.get("name", "Unknown"), runtime, state, already_booted]))
            raise SystemExit(0)

raise SystemExit(1)
' "$udid"
}

select_simulator() {
  if [[ -n "${SIMULATOR_ID:-}" ]]; then
    describe_simulator "$SIMULATOR_ID"
    return
  fi

  xcrun simctl list -j | /usr/bin/python3 -c '
import json
import re
import sys

payload = json.load(sys.stdin)
devices = payload.get("devices", {})

def runtime_version(identifier):
    match = re.search(r"iOS-([0-9-]+)$", identifier)
    if not match:
        return None
    parts = tuple(int(part) for part in match.group(1).split("-") if part)
    return parts or None

newest = None
for runtime in payload.get("runtimes", []):
    if not runtime.get("isAvailable"):
        continue
    identifier = runtime.get("identifier", "")
    version = runtime_version(identifier)
    if version is None:
        continue
    if newest is None or version > newest[0]:
        newest = (version, identifier)

if newest is None:
    raise SystemExit(1)

runtime_identifier = newest[1]
iphones = []
for device in devices.get(runtime_identifier, []):
    if not device.get("isAvailable"):
        continue
    if not device.get("name", "").startswith("iPhone"):
        continue
    iphones.append(device)

if not iphones:
    raise SystemExit(1)

chosen = next((device for device in iphones if device.get("state") == "Booted"), iphones[0])
state = chosen.get("state", "Unknown")
already_booted = "true" if state == "Booted" else "false"
print("\t".join([
    chosen["udid"],
    chosen.get("name", "Unknown"),
    runtime_identifier,
    state,
    already_booted,
]))
'
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  if [[ -n "${SIMULATOR_ID:-}" ]]; then
    select_simulator || {
      echo "Simulator override does not exist: ${SIMULATOR_ID}" >&2
      exit 1
    }
  else
    select_simulator || {
      echo "No available iPhone simulator found" >&2
      exit 1
    }
  fi
fi
