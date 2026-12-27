#!/usr/bin/env bash
set -euo pipefail

PACKAGE="com.esmairo.vpnclient"
PROBE_URI=""
EXPECTED_PUBLIC_IP=""
OUTPUT_DIR="device-evidence/android"
TEST_NETWORK_CHANGE=0

while (($#)); do
  case "$1" in
    --package) PACKAGE="$2"; shift 2 ;;
    --probe-uri) PROBE_URI="$2"; shift 2 ;;
    --expected-public-ip) EXPECTED_PUBLIC_IP="$2"; shift 2 ;;
    --output) OUTPUT_DIR="$2"; shift 2 ;;
    --network-change) TEST_NETWORK_CHANGE=1; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$PROBE_URI" ]]; then
  echo "--probe-uri is required and must point to an authorized IP-observation endpoint." >&2
  exit 2
fi
command -v adb >/dev/null
[[ "$(adb get-state)" == "device" ]]
mkdir -p "$OUTPUT_DIR"

snapshot() {
  local name="$1"
  {
    echo "capturedAtUtc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "--- connectivity ---"
    adb shell dumpsys connectivity
    echo "--- routes ---"
    adb shell ip route show table all
    echo "--- addresses ---"
    adb shell ip address show
    echo "--- resolver ---"
    adb shell dumpsys netd 2>/dev/null || true
  } >"$OUTPUT_DIR/$name.txt"
}

vpn_visible() {
  adb shell dumpsys connectivity | grep -Eq 'TRANSPORT_VPN|VPN.*CONNECTED'
}

snapshot before
if vpn_visible; then
  echo "A VPN transport already exists before launch; clear the lab baseline to avoid false attribution." >&2
  exit 1
fi
adb shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null

for _ in $(seq 1 60); do
  if vpn_visible; then break; fi
  sleep 2
done
if ! vpn_visible; then
  snapshot connection-timeout
  echo "No Android VPN transport appeared within 120 seconds. Pre-provision a default profile and enable Connect on launch." >&2
  exit 1
fi
snapshot connected

if adb shell 'command -v curl >/dev/null 2>&1'; then
  adb shell curl --fail --silent --show-error --max-time 20 "$PROBE_URI" \
    >"$OUTPUT_DIR/connected-probe.txt"
elif adb shell 'toybox wget --help >/dev/null 2>&1'; then
  adb shell toybox wget -q -O - "$PROBE_URI" \
    >"$OUTPUT_DIR/connected-probe.txt"
else
  echo "The device has neither curl nor toybox wget; an on-device traffic probe is required." >&2
  exit 1
fi
if [[ -n "$EXPECTED_PUBLIC_IP" ]] &&
   ! grep -Fq "$EXPECTED_PUBLIC_IP" "$OUTPUT_DIR/connected-probe.txt"; then
  echo "The on-device probe did not contain expected public IP $EXPECTED_PUBLIC_IP." >&2
  exit 1
fi

if ((TEST_NETWORK_CHANGE)); then
  adb shell svc wifi disable
  sleep 5
  snapshot wifi-disabled
  adb shell svc wifi enable
  for _ in $(seq 1 30); do
    if vpn_visible; then break; fi
    sleep 2
  done
  if ! vpn_visible; then
    snapshot recovery-timeout
    echo "The VPN transport did not recover after the Wi-Fi cycle." >&2
    exit 1
  fi
  snapshot recovered
fi

cat >"$OUTPUT_DIR/result.json" <<JSON
{
  "status": "DEVICE VERIFIED",
  "package": "$PACKAGE",
  "networkChangeTested": $([[ $TEST_NETWORK_CHANGE == 1 ]] && echo true || echo false),
  "capturedAtUtc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
JSON

echo "Device evidence written to $OUTPUT_DIR. Disconnect the lab VPN from ESMAIRO V before removing the device." 
