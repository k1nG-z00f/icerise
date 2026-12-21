#!/bin/bash
# IceRise instance servers on SRV54 (run with sudo). Idempotent.
# Always-on design (agreed with the main session, Phase F): icerise-instance@7778..7781 each run
# `--instance=reactor`, play one Sunk Reactor run, quit (exit 0), and systemd restarts them fresh.
# Usage: icerise-instance-setup.sh [install|enable]
#   install (default): write the unit and remove the old path-activated units; start nothing.
#   enable: also enable and (re)start the 4 instance units.
set -euo pipefail
MODE="${1:-install}"
PORTS="7778 7779 7780 7781"

# Remove the earlier on-demand (path-activated) design.
for p in 7778 7779 7780 7781 7782 7783 7784 7785; do
  systemctl disable --now "icerise-instance@$p.path" >/dev/null 2>&1 || true
done
rm -f /etc/systemd/system/icerise-instance@.path
rm -rf /var/lib/icerise/instances

cat >/etc/systemd/system/icerise-instance@.service <<'EOF'
[Unit]
Description=IceRise instance server (Sunk Reactor, UDP %i)
After=network-online.target icerise@7777.service
StartLimitIntervalSec=600
StartLimitBurst=10

[Service]
Type=simple
User=icerise
Group=icerise
Environment=HOME=/var/lib/icerise
WorkingDirectory=/opt/icerise
ExecStart=/opt/icerise/godot --headless --path /opt/icerise/project -- --server-mode --port=%i --instance=reactor
Restart=always
RestartSec=5
RuntimeMaxSec=1800
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/var/lib/icerise /opt/icerise/project

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl reset-failed 'icerise-instance@*' >/dev/null 2>&1 || true
if [ "$MODE" = "enable" ]; then
  for p in $PORTS; do
    systemctl enable "icerise-instance@$p.service" >/dev/null
    systemctl restart "icerise-instance@$p.service"
  done
fi
echo INSTANCE_SETUP_OK "$MODE"
