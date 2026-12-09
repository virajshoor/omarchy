# Quiesce PCIe devices, speaker amplifiers, and empty USB-C wakeup sources
# during s2idle on Apple Silicon Macs so the chassis stays cool in sleep.

systemd_dir=${OMARCHY_APPLE_SLEEP_SYSTEMD_DIR:-/etc/systemd/system}
udev_rules_dir=${OMARCHY_APPLE_SLEEP_UDEV_RULES_DIR:-/etc/udev/rules.d}
modprobe_dir=${OMARCHY_APPLE_SLEEP_MODPROBE_DIR:-/etc/modprobe.d}
run_udev_dir=${OMARCHY_APPLE_SLEEP_RUN_UDEV_DIR:-/run/udev}

if omarchy-hw-aarch64-apple; then
  install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-apple-silicon-sleep.conf" \
    "$systemd_dir/systemd-suspend.service.d/50-omarchy-apple-silicon-sleep.conf"
  install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-apple-silicon-sleep.conf" \
    "$systemd_dir/systemd-suspend-then-hibernate.service.d/50-omarchy-apple-silicon-sleep.conf"

  mkdir -p "$udev_rules_dir"
  cat >"$udev_rules_dir/90-omarchy-apple-silicon-power.rules" <<'RULES'
# Apple Silicon PCIe runtime PM and Wi-Fi wakeup suppression.
ACTION=="add|bind|change", SUBSYSTEM=="pci", DRIVER=="sdhci-pci|hci_bcm4377|pcieport", TEST=="power/control", ATTR{power/control}="auto"
ACTION=="add|bind|change", SUBSYSTEM=="pci", DRIVER=="brcmfmac", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
RULES

  mkdir -p "$modprobe_dir"
  cat >"$modprobe_dir/50-omarchy-apple-brcmfmac-awdl.conf" <<'EOF'
# Disable unused Broadcom AWDL interface creation on Apple Silicon Wi-Fi.
options brcmfmac awdl=0
EOF

  if [[ ($udev_rules_dir == "/etc/udev/rules.d" || -n ${OMARCHY_APPLE_SLEEP_RUN_UDEV_DIR:-}) && -d $run_udev_dir ]] &&
    ! systemd-detect-virt --chroot -q 2>/dev/null &&
    command -v udevadm >/dev/null 2>&1; then
    udevadm control --reload >/dev/null 2>&1 || true
  fi
fi
