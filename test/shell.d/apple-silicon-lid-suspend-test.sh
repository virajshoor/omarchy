#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# 1. Sensor discovery, external-monitor detection, and AC logind policy respect
sysfs="$test_tmp/sys"
logind_dir="$test_tmp/etc/systemd/logind.conf.d"
mkdir -p \
  "$sysfs/bus/iio/devices/iio:device0" \
  "$sysfs/bus/iio/devices/iio:device2" \
  "$sysfs/class/drm/card0-eDP-1" \
  "$sysfs/class/drm/card0-DP-1" \
  "$sysfs/class/power_supply/macsmc-ac" \
  "$logind_dir"

echo "other-sensor" >"$sysfs/bus/iio/devices/iio:device0/name"
echo "aop-sensors-las" >"$sysfs/bus/iio/devices/iio:device2/name"
echo "95" >"$sysfs/bus/iio/devices/iio:device2/in_angl_raw"
echo "connected" >"$sysfs/class/drm/card0-eDP-1/status"
echo "disconnected" >"$sysfs/class/drm/card0-DP-1/status"
echo "Mains" >"$sysfs/class/power_supply/macsmc-ac/type"
echo "1" >"$sysfs/class/power_supply/macsmc-ac/online"
printf '[Login]\nHandleLidSwitchExternalPower=ignore\n' >"$logind_dir/30-lid-external-power.conf"

out=$(OMARCHY_TEST_MODE=1 \
  OMARCHY_SYSFS_ROOT="$sysfs" \
  OMARCHY_LOGIND_CONF_DIR="$logind_dir" \
  "$ROOT/bin/omarchy-apple-silicon-lid-suspend" status)

grep -qxF "sensor=$sysfs/bus/iio/devices/iio:device2/in_angl_raw" <<<"$out" || fail "must discover aop-sensors-las" "$out"
grep -qxF "angle_deg=95" <<<"$out" || fail "must report lid angle" "$out"
grep -qxF "external_monitor=no" <<<"$out" || fail "must ignore internal eDP-1" "$out"
grep -qxF "ac_policy_ignore=yes" <<<"$out" || fail "must respect HandleLidSwitchExternalPower=ignore on AC" "$out"
pass "discovers aop-sensors-las and respects stock AC ignore policy"

# 2. Connected external monitor triggers clamshell skip; battery clears AC ignore
echo "connected" >"$sysfs/class/drm/card0-DP-1/status"
echo "0" >"$sysfs/class/power_supply/macsmc-ac/online"
out2=$(OMARCHY_TEST_MODE=1 \
  OMARCHY_SYSFS_ROOT="$sysfs" \
  OMARCHY_LOGIND_CONF_DIR="$logind_dir" \
  "$ROOT/bin/omarchy-apple-silicon-lid-suspend" status)
grep -qxF "external_monitor=yes" <<<"$out2" || fail "must detect connected external monitor" "$out2"
grep -qxF "ac_policy_ignore=no" <<<"$out2" || fail "must allow lid suspend on battery" "$out2"
pass "detects external monitor clamshell mode and battery power"

# 3. Desktop Apple Silicon (no system battery) skips service install
mock_bin="$test_tmp/bin"
mkdir -p "$mock_bin"
cat >"$mock_bin/omarchy-hw-aarch64-apple" <<'SH'
#!/bin/bash
exit 0
SH
chmod +x "$mock_bin/omarchy-hw-aarch64-apple"

desktop_systemd="$test_tmp/desktop-systemd"
PATH="$mock_bin:$ROOT/bin:$PATH" \
  OMARCHY_PATH="$ROOT" \
  OMARCHY_APPLE_LID_SYSTEMD_DIR="$desktop_systemd" \
  OMARCHY_APPLE_LID_POWER_SUPPLY_DIR="$sysfs/class/power_supply" \
  bash -eE -c 'source "$1"' bash "$ROOT/install/hardware/apple/fix-apple-silicon-lid-suspend.sh"
[[ ! -e $desktop_systemd ]] || fail "desktop Apple Silicon without battery must not install lid watcher"
pass "desktop Apple Silicon skips lid-angle suspend watcher"
