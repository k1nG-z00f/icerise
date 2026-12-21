#!/usr/bin/env bash
# Install / update the accounts API on SRV54. Run on the server as a sudo user from a
# directory holding app.py, requirements.txt, icerise-accounts.service and Caddyfile.
#   scp -r server/accounts srv54:/tmp/icerise-accounts && ssh srv54 'bash /tmp/icerise-accounts/deploy.sh'
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"

if ! id icerise-accounts >/dev/null 2>&1; then
	sudo useradd --system --home /opt/icerise-accounts --shell /usr/sbin/nologin icerise-accounts
fi
sudo install -d -o root -g root -m 0755 /opt/icerise-accounts
sudo install -d -o icerise-accounts -g icerise-accounts -m 0750 /var/lib/icerise-accounts
sudo install -m 0644 "$SRC/app.py" "$SRC/requirements.txt" /opt/icerise-accounts/
if [ ! -x /opt/icerise-accounts/venv/bin/python ]; then
	sudo python3 -m venv /opt/icerise-accounts/venv
fi
sudo /opt/icerise-accounts/venv/bin/pip install --quiet --upgrade -r /opt/icerise-accounts/requirements.txt
sudo install -m 0644 "$SRC/icerise-accounts.service" /etc/systemd/system/icerise-accounts.service
sudo systemctl daemon-reload
sudo systemctl enable icerise-accounts >/dev/null
sudo systemctl restart icerise-accounts

if command -v caddy >/dev/null; then
	sudo install -d -o caddy -g caddy /var/log/caddy
	# /etc/caddy/Caddyfile is shared with other sites (e.g. mpayette.com): never
	# overwrite it. Only install our block when the file has no icerise-api site yet;
	# after that, edit our block in place by hand.
	if ! sudo grep -q '^icerise-api\.mpayette\.com' /etc/caddy/Caddyfile 2>/dev/null; then
		printf '\n' | sudo tee -a /etc/caddy/Caddyfile >/dev/null
		sudo sed -n '/^icerise-api\.mpayette\.com/,/^}/p' "$SRC/Caddyfile" | sudo tee -a /etc/caddy/Caddyfile >/dev/null
		sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
		sudo systemctl reload-or-restart caddy
	fi
fi
sleep 1
curl -fsS http://127.0.0.1:8710/health && echo
