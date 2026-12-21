#!/bin/bash
# IceRise dedicated server setup / redeploy on SRV54 (run with sudo). Idempotent.
# Expects the project tarball at /tmp/icerise-project.tgz.
set -euo pipefail
VER=4.7.2-stable
ZIP=Godot_v${VER}_linux.x86_64.zip
BASE=https://github.com/godotengine/godot/releases/download/${VER}

# 0. one-time migration from the old "firefall" names
if [ -f /etc/systemd/system/firefall@.service ]; then
  for u in $(systemctl list-units --all --plain --no-legend 'firefall@*' | awk '{print $1}'); do
    systemctl disable --now "$u" || true
  done
  rm -f /etc/systemd/system/firefall@.service
  systemctl daemon-reload
fi
[ -d /opt/firefall ] && [ ! -d /opt/icerise ] && mv /opt/firefall /opt/icerise
[ -d /var/lib/firefall ] && [ ! -d /var/lib/icerise ] && mv /var/lib/firefall /var/lib/icerise
id firefall >/dev/null 2>&1 && userdel firefall
[ -f /etc/nftables.conf.bak-firefall ] && mv /etc/nftables.conf.bak-firefall /etc/nftables.conf.bak-icerise
sed -i 's|# Firefall dedicated game servers (systemd firefall@<port>)|# IceRise dedicated game servers (systemd icerise@<port>)|' /etc/nftables.conf

# 1. service account
id icerise >/dev/null 2>&1 || useradd --system --home-dir /var/lib/icerise --shell /usr/sbin/nologin icerise
mkdir -p /opt/icerise /var/lib/icerise

# 2. Godot binary (checksum-verified)
if [ ! -x /opt/icerise/godot ]; then
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/$ZIP" "$BASE/$ZIP"
  curl -fsSL -o "$tmp/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
  (cd "$tmp" && grep " $ZIP\$" SHA512-SUMS.txt | sha512sum -c -)
  unzip -q -o "$tmp/$ZIP" -d "$tmp"
  install -m 0755 "$tmp/Godot_v${VER}_linux.x86_64" /opt/icerise/godot
  rm -rf "$tmp"
fi

# 3. project
rm -rf /opt/icerise/project.new
mkdir -p /opt/icerise/project.new
tar --warning=no-unknown-keyword -xzf /tmp/icerise-project.tgz -C /opt/icerise/project.new
if [ -d /opt/icerise/project/.godot ]; then cp -a /opt/icerise/project/.godot /opt/icerise/project.new/; fi
rm -rf /opt/icerise/project
mv /opt/icerise/project.new /opt/icerise/project
chown -R icerise:icerise /opt/icerise/project /var/lib/icerise
sudo -u icerise HOME=/var/lib/icerise timeout 600 /opt/icerise/godot --headless --path /opt/icerise/project --import >/var/lib/icerise/import.log 2>&1 || true

# 4. systemd template unit: icerise@<port>
cat >/etc/systemd/system/icerise@.service <<'EOF'
[Unit]
Description=IceRise dedicated game server (UDP %i)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=icerise
Group=icerise
Environment=HOME=/var/lib/icerise
WorkingDirectory=/opt/icerise
ExecStart=/opt/icerise/godot --headless --path /opt/icerise/project -- --server-mode --port=%i
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/var/lib/icerise /opt/icerise/project

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload

# 5. firewall: persisted in nftables.conf, applied live without a full reload
#    (the conf starts with `flush ruleset`, which would wipe Tailscale's runtime tables)
if ! grep -q "7777-7785" /etc/nftables.conf; then
  cp -a /etc/nftables.conf /etc/nftables.conf.bak-icerise
  sed -i 's|^    udp dport 41641 accept$|    udp dport 41641 accept\n    # IceRise dedicated game servers (systemd icerise@<port>), added 2026-12-02.\n    udp dport 7777-7785 accept|' /etc/nftables.conf
  nft -c -f /etc/nftables.conf
fi
nft list chain inet filter input | grep -q "7777-7785" || nft add rule inet filter input udp dport 7777-7785 accept

systemctl enable icerise@7777
systemctl restart icerise@7777
echo SETUP_OK
