# Trigger suspend at 1 degree on Apple Silicon MacBooks via the AOP lid-angle
# sensor (aop-sensors-las), since the SMC lid switch only fires at ~0 degrees.
# Only enabled on Apple Silicon laptops (machines with a system battery).

systemd_dir=${OMARCHY_APPLE_LID_SYSTEMD_DIR:-/etc/systemd/system}
power_supply_dir=${OMARCHY_APPLE_LID_POWER_SUPPLY_DIR:-/sys/class/power_supply}

has_system_battery() {
  local supply
  for supply in "$power_supply_dir"/*; do
    [[ -r $supply/type && $(<"$supply/type") == "Battery" ]] || continue
    if [[ -r $supply/scope && $(<"$supply/scope") == "Device" ]]; then
      continue
    fi
    return 0
  done
  return 1
}

if omarchy-hw-aarch64-apple && has_system_battery; then
  install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-apple-silicon-lid-suspend.service" \
    "$systemd_dir/omarchy-apple-silicon-lid-suspend.service"

  if [[ $systemd_dir == "/etc/systemd/system" ]]; then
    systemctl enable omarchy-apple-silicon-lid-suspend.service
    if [[ ${OMARCHY_IMAGE_DEFERRED_HARDWARE:-} == "1" ]]; then
      systemctl start --no-block omarchy-apple-silicon-lid-suspend.service || true
    fi
  fi
fi
