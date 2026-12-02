#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/select-simulator.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "simctl" && "${2:-}" == "list" ]]; then
  cat "$SIMCTL_LIST_JSON"
  exit 0
fi
echo "unexpected xcrun invocation: $*" >&2
exit 1
EOF
chmod +x "$TMP_DIR/xcrun"

export PATH="$TMP_DIR:$PATH"
unset SIMULATOR_ID

cat > "$TMP_DIR/default.json" <<'EOF'
{
  "devices": {
    "com.apple.CoreSimulator.SimRuntime.iOS-26-2": [
      {
        "udid": "OLD-BOOTED",
        "name": "iPhone Old",
        "state": "Booted",
        "isAvailable": true
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
      {
        "udid": "NEW-IPAD",
        "name": "iPad",
        "state": "Booted",
        "isAvailable": true
      },
      {
        "udid": "NEW-FIRST",
        "name": "iPhone First",
        "state": "Shutdown",
        "isAvailable": true
      },
      {
        "udid": "NEW-LATER",
        "name": "iPhone Later",
        "state": "Shutdown",
        "isAvailable": true
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-28-0": [
      {
        "udid": "UNAVAILABLE-PHONE",
        "name": "iPhone Future",
        "state": "Shutdown",
        "isAvailable": true
      }
    ]
  },
  "runtimes": [
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-2",
      "name": "iOS 26.2",
      "isAvailable": true
    },
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-28-0",
      "name": "iOS 28.0",
      "isAvailable": false
    },
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-1",
      "name": "iOS 27.1",
      "isAvailable": true
    }
  ]
}
EOF

cat > "$TMP_DIR/booted-newest.json" <<'EOF'
{
  "devices": {
    "com.apple.CoreSimulator.SimRuntime.iOS-26-2": [
      {
        "udid": "OLD-BOOTED",
        "name": "iPhone Old",
        "state": "Booted",
        "isAvailable": true
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
      {
        "udid": "NEW-FIRST",
        "name": "iPhone First",
        "state": "Shutdown",
        "isAvailable": true
      },
      {
        "udid": "NEW-BOOTED",
        "name": "iPhone Booted",
        "state": "Booted",
        "isAvailable": true
      }
    ]
  },
  "runtimes": [
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-2",
      "name": "iOS 26.2",
      "isAvailable": true
    },
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-1",
      "name": "iOS 27.1",
      "isAvailable": true
    }
  ]
}
EOF

assert_choice() {
  local selection="$1"
  local expected_name="$2"
  local expected_runtime="$3"
  local expected_booted="$4"
  local label="$5"
  local _udid name runtime _state booted

  IFS=$'\t' read -r _udid name runtime _state booted <<< "$selection"
  if [[ "$name" != "$expected_name" || "$runtime" != "$expected_runtime" || "$booted" != "$expected_booted" ]]; then
    echo "FAIL $label" >&2
    echo "  got name=$name runtime=$runtime booted=$booted" >&2
    exit 1
  fi
  echo "ok $label: $name on ${runtime##*.} (booted=$booted)"
}

export SIMCTL_LIST_JSON="$TMP_DIR/default.json"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone First" "com.apple.CoreSimulator.SimRuntime.iOS-27-1" "false" "newest runtime, ignore booted older runtime"

export SIMCTL_LIST_JSON="$TMP_DIR/booted-newest.json"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone Booted" "com.apple.CoreSimulator.SimRuntime.iOS-27-1" "true" "reuse booted iPhone on the newest runtime"

export SIMULATOR_ID="OLD-BOOTED"
export SIMCTL_LIST_JSON="$TMP_DIR/default.json"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone Old" "com.apple.CoreSimulator.SimRuntime.iOS-26-2" "true" "SIMULATOR_ID override"

export SIMULATOR_ID="MISSING"
if select_simulator >/dev/null; then
  echo "FAIL missing SIMULATOR_ID should not select a device" >&2
  exit 1
fi
echo "ok missing SIMULATOR_ID is rejected"
unset SIMULATOR_ID

echo "select_simulator tests passed"
