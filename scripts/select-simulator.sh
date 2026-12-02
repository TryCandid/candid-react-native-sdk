#!/usr/bin/env bash

repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

read_deployment_target() {
  /usr/bin/python3 - "$(repo_root)" "${EXAMPLE_IOS_PROJECT:-}" <<'PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
override = sys.argv[2]

def version_tuple(value):
    parts = tuple(int(part) for part in str(value).split(".") if part)
    return parts or None

def versions_in(text):
    found = []
    found.extend(re.findall(r"IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+)", text))
    found.extend(re.findall(r"platform :ios, '([0-9.]+)'", text))
    found.extend(re.findall(r"\|\| '([0-9.]+)'", text))
    return found

def max_version(raw_versions):
    parsed = [version for version in (version_tuple(item) for item in raw_versions) if version]
    if not parsed:
        return None
    best = max(parsed)
    return ".".join(str(part) for part in best)

candidates = []
if override:
    path = Path(override)
    if not path.is_file():
        print(
            f"Could not read the example app iOS deployment target from {path}",
            file=sys.stderr,
        )
        raise SystemExit(1)
    candidates.extend(versions_in(path.read_text()))
else:
    ios = root / "example" / "ios"
    if ios.is_dir():
        for project in ios.rglob("project.pbxproj"):
            if "Pods" in project.parts:
                continue
            candidates.extend(versions_in(project.read_text()))
        properties = ios / "Podfile.properties.json"
        if not candidates and properties.is_file():
            value = json.loads(properties.read_text()).get("ios.deploymentTarget")
            if value:
                candidates.append(str(value))
        podfile = ios / "Podfile"
        if not candidates and podfile.is_file():
            candidates.extend(versions_in(podfile.read_text()))
    app_json = root / "example" / "app.json"
    if not candidates and app_json.is_file():
        value = (
            json.loads(app_json.read_text())
            .get("expo", {})
            .get("ios", {})
            .get("deploymentTarget")
        )
        if value:
            candidates.append(str(value))
    if not candidates:
        example = root / "example"
        if example.is_dir():
            for podspec in example.rglob("*.podspec"):
                if "node_modules" in podspec.parts or "Pods" in podspec.parts:
                    continue
                candidates.extend(re.findall(r":ios\s*=>\s*'([0-9.]+)'", podspec.read_text()))

chosen = max_version(candidates)
if not chosen:
    print(
        "Could not read the example app iOS deployment target from the Xcode project, Podfile, or app.json.",
        file=sys.stderr,
    )
    raise SystemExit(1)
print(chosen)
PY
}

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
    if ! describe_simulator "$SIMULATOR_ID"; then
      echo "Simulator override does not exist: ${SIMULATOR_ID}" >&2
      return 1
    fi
    return 0
  fi

  local floor
  floor="$(read_deployment_target)" || return 1

  xcrun simctl list -j | /usr/bin/python3 -c '
import json
import re
import sys

floor_text = sys.argv[1]
floor = tuple(int(part) for part in floor_text.split(".") if part)
payload = json.load(sys.stdin)
devices = payload.get("devices", {})

def runtime_version(identifier):
    match = re.search(r"iOS-([0-9-]+)$", identifier)
    if not match:
        return None
    parts = tuple(int(part) for part in match.group(1).split("-") if part)
    return parts or None

def iphone_devices(identifier):
    found = []
    for device in devices.get(identifier, []):
        if not device.get("isAvailable"):
            continue
        if not device.get("name", "").startswith("iPhone"):
            continue
        found.append(device)
    return found

eligible = []
for runtime in payload.get("runtimes", []):
    if not runtime.get("isAvailable"):
        continue
    identifier = runtime.get("identifier", "")
    version = runtime_version(identifier)
    if version is None or version < floor:
        continue
    iphones = iphone_devices(identifier)
    if not iphones:
        continue
    eligible.append((version, identifier, iphones))

if not eligible:
    print(
        "No iPhone simulator is available on an iOS runtime at or above the example deployment target (%s)."
        % floor_text,
        file=sys.stderr,
    )
    raise SystemExit(1)

eligible.sort(key=lambda item: item[0], reverse=True)
_version, runtime_identifier, iphones = eligible[0]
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
' "$floor"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  select_simulator
fi
