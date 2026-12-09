#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

sysfs="$test_tmp/sys"
proc_sys="$test_tmp/proc-sys"
cgroup="$test_tmp/cgroup"
mkdir -p \
  "$sysfs/module/pcie_aspm/parameters" \
  "$sysfs/devices/system/cpu/cpuidle" \
  "$sysfs/devices/system/cpu/cpufreq/policy0/schedutil" \
  "$sysfs/devices/system/cpu/cpufreq/policy2/schedutil" \
  "$sysfs/devices/system/cpu/cpu0" \
  "$sysfs/devices/system/cpu/cpu2" \
  "$proc_sys/vm" \
  "$cgroup/user.slice/user-1000.slice/user@1000.service/background.slice"

echo "[default] performance powersave powersupersave" >"$sysfs/module/pcie_aspm/parameters/policy"
echo "ladder menu teo" >"$sysfs/devices/system/cpu/cpuidle/available_governors"
echo "menu" >"$sysfs/devices/system/cpu/cpuidle/current_governor"
echo "1" >"$sysfs/devices/system/cpu/cpufreq/boost"

echo "2064000" >"$sysfs/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq"
echo "2064000" >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_max_freq"
echo "schedutil" >"$sysfs/devices/system/cpu/cpufreq/policy0/scaling_governor"
echo "75" >"$sysfs/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us"

echo "3228000" >"$sysfs/devices/system/cpu/cpufreq/policy2/cpuinfo_max_freq"
echo "3228000" >"$sysfs/devices/system/cpu/cpufreq/policy2/scaling_max_freq"
echo "schedutil" >"$sysfs/devices/system/cpu/cpufreq/policy2/scaling_governor"
echo "84" >"$sysfs/devices/system/cpu/cpufreq/policy2/schedutil/rate_limit_us"

echo "456" >"$sysfs/devices/system/cpu/cpu0/cpu_capacity"
echo "1024" >"$sysfs/devices/system/cpu/cpu2/cpu_capacity"
echo "1500" >"$proc_sys/vm/dirty_writeback_centisecs"
echo "3000" >"$proc_sys/vm/dirty_expire_centisecs"
echo "max" >"$cgroup/user.slice/user-1000.slice/user@1000.service/background.slice/cpu.uclamp.max"

run_tuner() {
  OMARCHY_TEST_MODE=1 \
    OMARCHY_SYSFS_ROOT="$sysfs" \
    OMARCHY_PROC_SYS_ROOT="$proc_sys" \
    OMARCHY_CGROUP_ROOT="$cgroup" \
    OMARCHY_MOCK_AC_ONLINE="$1" \
    OMARCHY_MOCK_PROFILE="$2" \
    "$ROOT/bin/omarchy-apple-silicon-power" apply
}

# 1. Battery + balanced
run_tuner 0 balanced
[[ $(<"$sysfs/module/pcie_aspm/parameters/policy") == "powersupersave" ]] || fail "must apply powersupersave ASPM"
[[ $(<"$sysfs/devices/system/cpu/cpuidle/current_governor") == "teo" ]] || fail "must apply teo cpuidle governor"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us") == "250" ]] || fail "E-core rate_limit_us mismatch on battery"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy2/schedutil/rate_limit_us") == "2500" ]] || fail "P-core rate_limit_us mismatch on battery"
[[ $(<"$proc_sys/vm/dirty_writeback_centisecs") == "6000" ]] || fail "dirty_writeback must coalesce to 60s on battery"
[[ $(<"$cgroup/user.slice/user-1000.slice/user@1000.service/background.slice/cpu.uclamp.max") == "44" ]] || fail "background.slice must clamp to E-core capacity (44%)"
pass "battery balanced tunes ASPM, teo, E/P-core rates, writeback, and uclamp"

# 2. AC + balanced
run_tuner 1 balanced
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy2/schedutil/rate_limit_us") == "1500" ]] || fail "P-core rate_limit_us mismatch on AC"
[[ $(<"$proc_sys/vm/dirty_writeback_centisecs") == "1500" ]] || fail "dirty_writeback must restore to 15s on AC"
[[ $(<"$cgroup/user.slice/user-1000.slice/user@1000.service/background.slice/cpu.uclamp.max") == "max" ]] || fail "background.slice must unclamp on AC"
pass "AC balanced restores AC writeback and unclamps background.slice"

# 3. power-saver disables boost; performance re-enables boost and uncapped max freq
run_tuner 0 power-saver
[[ $(<"$sysfs/devices/system/cpu/cpufreq/boost") == "0" ]] || fail "power-saver must disable boost"
echo "2000000" >"$sysfs/devices/system/cpu/cpufreq/policy2/scaling_max_freq"
run_tuner 1 performance
[[ $(<"$sysfs/devices/system/cpu/cpufreq/boost") == "1" ]] || fail "performance must enable boost"
[[ $(<"$sysfs/devices/system/cpu/cpufreq/policy2/scaling_max_freq") == "3228000" ]] || fail "performance must uncap scaling_max_freq"
pass "power-saver and performance profiles toggle boost and max freq cleanly"
