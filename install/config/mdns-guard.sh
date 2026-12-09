# Rate-limit inbound mDNS floods and cap avahi-daemon CPU/cache usage so busy
# LANs cannot pin a CPU core and drain laptop battery.

systemd_dir=${OMARCHY_MDNS_SYSTEMD_DIR:-/etc/systemd/system}
nft_dir=${OMARCHY_MDNS_NFT_DIR:-/etc/nftables.d}

install -Dm644 "$OMARCHY_PATH/default/nftables/omarchy-mdns-guard.nft" \
  "$nft_dir/omarchy-mdns-guard.nft"
install -Dm644 "$OMARCHY_PATH/default/systemd/system/omarchy-mdns-guard.service" \
  "$systemd_dir/omarchy-mdns-guard.service"
install -Dm644 "$OMARCHY_PATH/default/systemd/system/avahi-daemon.service.d/50-omarchy-cpu-cap.conf" \
  "$systemd_dir/avahi-daemon.service.d/50-omarchy-cpu-cap.conf"

if [[ $systemd_dir == "/etc/systemd/system" ]]; then
  systemctl enable omarchy-mdns-guard.service
fi
