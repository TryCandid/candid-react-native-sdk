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
if [[ "${1:-}" == "simctl" && "${2:-}" == "create" ]]; then
  printf '%s\n' "$*" >> "${SIMCTL_CREATE_LOG:?}"
  if [[ "${SIMCTL_CREATE_FAIL:-}" == "1" ]]; then
    echo "create failed" >&2
    exit 1
  fi
  printf '%s\n' "CREATED-UDID"
  exit 0
fi
echo "unexpected xcrun invocation: $*" >&2
exit 1
EOF
chmod +x "$TMP_DIR/xcrun"

export PATH="$TMP_DIR:$PATH"
export SIMCTL_CREATE_LOG="$TMP_DIR/creates.log"
: > "$SIMCTL_CREATE_LOG"
unset SIMULATOR_ID
unset SIMCTL_CREATE_FAIL

cat > "$TMP_DIR/floor-15.pbxproj" <<'EOF'
IPHONEOS_DEPLOYMENT_TARGET = 15.0;
EOF
cat > "$TMP_DIR/floor-27.pbxproj" <<'EOF'
IPHONEOS_DEPLOYMENT_TARGET = 27.0;
EOF
cat > "$TMP_DIR/floor-28.pbxproj" <<'EOF'
IPHONEOS_DEPLOYMENT_TARGET = 28.0;
EOF
export EXAMPLE_IOS_PROJECT="$TMP_DIR/floor-15.pbxproj"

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

assert_create_count() {
  local expected="$1"
  local label="$2"
  local count
  count="$(wc -l < "$SIMCTL_CREATE_LOG" | tr -d ' ')"
  if [[ "$count" != "$expected" ]]; then
    echo "FAIL $label create count=$count want=$expected" >&2
    cat "$SIMCTL_CREATE_LOG" >&2
    exit 1
  fi
}

export SIMCTL_LIST_JSON="$TMP_DIR/default.json"
: > "$SIMCTL_CREATE_LOG"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone First" "com.apple.CoreSimulator.SimRuntime.iOS-27-1" "false" "newest runtime, ignore booted older runtime"
assert_create_count 0 "an iPhone already exists"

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

cat > "$TMP_DIR/fallback.json" <<'EOF'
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
        "udid": "MID-FIRST",
        "name": "iPhone Middle",
        "state": "Shutdown",
        "isAvailable": true
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-28-0": [
      {
        "udid": "NEW-IPAD",
        "name": "iPad",
        "state": "Booted",
        "isAvailable": true
      }
    ]
  },
  "runtimes": [
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-28-0",
      "name": "iOS 28.0",
      "isAvailable": true,
      "supportedDeviceTypes": [
        { "name": "iPad", "productFamily": "iPad", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPad" },
        { "name": "iPhone 16", "productFamily": "iPhone", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-16" },
        { "name": "iPhone 18", "productFamily": "iPhone", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-18" }
      ]
    },
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-1",
      "name": "iOS 27.1",
      "isAvailable": true,
      "supportedDeviceTypes": [
        { "name": "iPhone Middle", "productFamily": "iPhone" }
      ]
    },
    {
      "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-2",
      "name": "iOS 26.2",
      "isAvailable": true,
      "supportedDeviceTypes": [
        { "name": "iPhone Old", "productFamily": "iPhone" }
      ]
    }
  ]
}
EOF

export EXAMPLE_IOS_PROJECT="$TMP_DIR/floor-15.pbxproj"
export SIMCTL_LIST_JSON="$TMP_DIR/fallback.json"
: > "$SIMCTL_CREATE_LOG"
unset SIMCTL_CREATE_FAIL
selection="$(select_simulator)"
assert_choice "$selection" "iPhone 18" "com.apple.CoreSimulator.SimRuntime.iOS-28-0" "false" "newest runtime with no iPhone creates one"
assert_create_count 1 "newest runtime with no iPhone"
if ! grep -q "simctl create iPhone 18 com.apple.CoreSimulator.SimDeviceType.iPhone-18 com.apple.CoreSimulator.SimRuntime.iOS-28-0" "$SIMCTL_CREATE_LOG"; then
  echo "FAIL create should use the newest iPhone device type on the newest runtime" >&2
  cat "$SIMCTL_CREATE_LOG" >&2
  exit 1
fi

export SIMCTL_CREATE_FAIL=1
: > "$SIMCTL_CREATE_LOG"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone Middle" "com.apple.CoreSimulator.SimRuntime.iOS-27-1" "false" "create failure falls back"
assert_create_count 1 "create failure"
unset SIMCTL_CREATE_FAIL

export EXAMPLE_IOS_PROJECT="$TMP_DIR/floor-27.pbxproj"
: > "$SIMCTL_CREATE_LOG"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone 18" "com.apple.CoreSimulator.SimRuntime.iOS-28-0" "false" "runtime below the floor is skipped"
assert_create_count 1 "runtime below the floor"

cat > "$TMP_DIR/floor-29.pbxproj" <<'EOF'
IPHONEOS_DEPLOYMENT_TARGET = 29.0;
EOF
export EXAMPLE_IOS_PROJECT="$TMP_DIR/floor-29.pbxproj"
: > "$SIMCTL_CREATE_LOG"
if selection="$(select_simulator 2>"$TMP_DIR/floor-error.txt")"; then
  echo "FAIL no runtime meets the floor should not select a device" >&2
  exit 1
fi
if ! grep -q "example deployment target (29.0)" "$TMP_DIR/floor-error.txt"; then
  echo "FAIL floor error should name the deployment target" >&2
  cat "$TMP_DIR/floor-error.txt" >&2
  exit 1
fi
assert_create_count 0 "no runtime meets the floor"
echo "ok no runtime meets the floor"

export EXAMPLE_IOS_PROJECT="$TMP_DIR/floor-28.pbxproj"
export SIMULATOR_ID="OLD-BOOTED"
: > "$SIMCTL_CREATE_LOG"
selection="$(select_simulator)"
assert_choice "$selection" "iPhone Old" "com.apple.CoreSimulator.SimRuntime.iOS-26-2" "true" "SIMULATOR_ID override below the floor"
assert_create_count 0 "SIMULATOR_ID override"
unset SIMULATOR_ID

echo "select_simulator tests passed"
