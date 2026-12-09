# Adaptive active power tuning for Apple Silicon Macs: PCIe ASPM, cpuidle teo,
# E/P-core schedutil rate limits, background.slice uclamp, and AC-only
# maintenance timers.

systemd_dir=${OMARCHY_APPLE_POWER_SYSTEMD_DIR:-/etc/systemd/system}

if omarchy-hw-aarch64-apple; then
  install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-apple-silicon-power.service" \
    "$systemd_dir/omarchy-apple-silicon-power.service"

  for unit in snapper-cleanup.service systemd-tmpfiles-clean.service archlinux-keyring-wkd-sync.service; do
    install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-battery-friendly.conf" \
      "$systemd_dir/$unit.d/50-omarchy-battery-friendly.conf"
  done

  if [[ $systemd_dir == "/etc/systemd/system" ]]; then
    systemctl enable omarchy-apple-silicon-power.service
    if [[ ${OMARCHY_IMAGE_DEFERRED_HARDWARE:-} == "1" ]]; then
      systemctl start --no-block omarchy-apple-silicon-power.service || true
    fi
  fi
fi
