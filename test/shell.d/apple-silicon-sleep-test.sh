#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# 1. Non-Apple-Silicon host skips installation cleanly
mock_non_apple="$test_tmp/non-apple-bin"
mkdir -p "$mock_non_apple"
cat >"$mock_non_apple/omarchy-hw-aarch64-apple" <<'SH'
#!/bin/bash
exit 1
SH
chmod +x "$mock_non_apple/omarchy-hw-aarch64-apple"

non_apple_etc="$test_tmp/non-apple-etc"
PATH="$mock_non_apple:$ROOT/bin:$PATH" \
  OMARCHY_PATH="$ROOT" \
  OMARCHY_APPLE_SLEEP_SYSTEMD_DIR="$non_apple_etc/systemd" \
  OMARCHY_APPLE_SLEEP_UDEV_RULES_DIR="$non_apple_etc/udev" \
  OMARCHY_APPLE_SLEEP_MODPROBE_DIR="$non_apple_etc/modprobe" \
  bash -eE -c 'source "$1"' bash "$ROOT/install/hardware/apple/fix-apple-silicon-sleep.sh"
[[ ! -e $non_apple_etc ]] || fail "non-Apple-Silicon host must not install sleep drop-ins"
pass "non-Apple-Silicon host skips sleep install"

# 2. Mock sysfs pre/post round-trip: CPU park/unpark, kbd backlight, empty vs occupied USB-C, double-pre guard, failsafe unpark
sysfs="$test_tmp/sys"
run_dir="$test_tmp/run"
mkdir -p \
  "$sysfs/class/leds/kbd_backlight" \
  "$sysfs/devices/system/cpu/cpufreq/policy0/schedutil" \
  "$sysfs/devices/platform/soc/382280000.usb/power" \
  "$sysfs/devices/platform/soc/502280000.usb/power" \
  "$sysfs/devices/platform/soc/502280000.usb/xhci-hcd.1" \
  "$sysfs/bus/pci/drivers/sdhci-pci/0000:01:00.0/power" \
  "$sysfs/module/pcie_aspm/parameters"

echo 128 >"$sysfs/class/leds/kbd_backlight/brightness"
echo 1 >"$sysfs/devices/system/cpu/cpufreq/boost"
echo 600000 >"$sysfs/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq"
echo 3228000 >"$sysfs/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq"
echo 3228000 >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq"
echo schedutil >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor"
echo "powersave schedutil performance" >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_available_governors"
echo 500 >"$sysfs/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us"
echo enabled >"$sysfs/devices/platform/soc/382280000.usb/power/wakeup"
echo enabled >"$sysfs/devices/platform/soc/502280000.usb/power/wakeup"
echo "[default] performance powersave powersupersave" >"$sysfs/module/pcie_aspm/parameters/policy"
echo on >"$sysfs/bus/pci/drivers/sdhci-pci/0000:01:00.0/power/control"
: >"$sysfs/bus/pci/drivers/sdhci-pci/unbind"
: >"$sysfs/bus/pci/drivers/sdhci-pci/bind"

mock_sleep_bin="$test_tmp/sleep-bin"
mkdir -p "$mock_sleep_bin"
cat >"$mock_sleep_bin/systemctl" <<'SH'
#!/bin/bash
exit 1
SH
chmod +x "$mock_sleep_bin/systemctl"

run_hook() {
  OMARCHY_TEST_MODE=1 \
    OMARCHY_SYSFS_ROOT="$sysfs" \
    OMARCHY_RUN_DIR="$run_dir" \
    OMARCHY_SYSTEMCTL_BIN="$mock_sleep_bin/systemctl" \
    OMARCHY_POWER_TUNE_BIN="/nonexistent" \
    "$ROOT/bin/omarchy-apple-silicon-sleep" "$@"
}

run_hook pre suspend
[[ $(<"$sysfs/class/leds/kbd_backlight/brightness") == "0" ]] || fail "pre must blank keyboard backlight"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor") == "powersave" ]] || fail "pre must park CPU governor"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq") == "600000" ]] || fail "pre must park CPU max freq"
[[ $(<"$sysfs/devices/platform/soc/382280000.usb/power/wakeup") == "disabled" ]] || fail "pre must disable empty USB-C wakeup"
[[ $(<"$sysfs/devices/platform/soc/502280000.usb/power/wakeup") == "enabled" ]] || fail "pre must preserve occupied USB-C wakeup"
[[ $(<"$sysfs/bus/pci/drivers/sdhci-pci/unbind") == "0000:01:00.0" ]] || fail "pre must unbind empty SD card reader"

# Double-pre must not overwrite original unparked snapshot
run_hook pre suspend
run_hook post suspend
[[ $(<"$sysfs/class/leds/kbd_backlight/brightness") == "128" ]] || fail "post must restore keyboard backlight after double-pre"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor") == "schedutil" ]] || fail "post must restore CPU governor"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq") == "3228000" ]] || fail "post must restore CPU max freq"
[[ $(<"$sysfs/devices/platform/soc/382280000.usb/power/wakeup") == "enabled" ]] || fail "post must restore empty USB-C wakeup"
pass "pre/post quiesces and restores hardware cleanly across double-pre"

# Failsafe unpark when state file is missing
echo powersave >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor"
echo 600000 >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq"
rm -f "$run_dir/state"
run_hook post suspend
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor") == "schedutil" ]] || fail "failsafe must unpark CPU governor"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq") == "3228000" ]] || fail "failsafe must unpark CPU max freq"
pass "failsafe unparks CPUs when state file is missing"
